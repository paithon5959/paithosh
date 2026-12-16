import QtQuick
import QtQuick.Layouts
import "../.."
import ".."
import "../common"

ColumnLayout {
    id: root

    property alias text: input.text
    readonly property alias composedText: input.composedText
    readonly property alias liveText: input.liveText
    property string placeholder: ""
    property string iconName: ""
    property bool clearable: true
    property bool password: false
    property bool soundEnabled: true
    property bool typeToSearch: false
    property string errorText: ""
    property string surface: "card" // "card" | "pill"
    property bool readOnly: false
    property int fontSize: 12
    property string fontFamily: Theme.fontSans
    property int fieldHeight: Theme.inputHeight
    property int radius: Theme.radiusInput
    readonly property bool inputFocused: input.activeFocus
    property alias inputItem: input

    signal accepted()
    signal escapePressed()
    signal cleared()

    function forceFocus() {
        input.forceActiveFocus();
    }

    function clear() {
        input.clearWithIme();
        root.cleared();
    }

    function selectAll() {
        input.selectAll();
    }

    function shake() {
        if (!Theme.reduceMotion) shakeAnim.restart();
    }

    Layout.fillWidth: true
    spacing: errorText !== "" ? 5 : 0
    opacity: enabled ? 1.0 : 0.42

    Item {
        Layout.fillWidth: true
        implicitHeight: root.fieldHeight
        height: root.fieldHeight

        Rectangle {
            id: box
            width: parent.width
            height: parent.height
            x: 0
            radius: root.radius
            clip: true
            color: root.surface === "pill" ? Theme.pillBg : Theme.cardBg
            border.width: 1
            border.color: root.errorText !== ""
                ? Theme.danger
                : (input.activeFocus
                    ? Theme.accent
                    : (hoverHandler.hovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24) : Theme.borderSubtle))

            Behavior on border.color {
                enabled: !Theme.reduceMotion
                ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
            }

            HoverHandler { id: hoverHandler }

            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: box; property: "x"; to: -8; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: box; property: "x"; to: 8; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: box; property: "x"; to: -6; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: box; property: "x"; to: 0; duration: 45; easing.type: Easing.OutCubic }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 6

                SvgIcon {
                    visible: root.iconName !== ""
                    sourceName: root.iconName
                    iconSize: 13
                    color: root.errorText !== ""
                        ? Theme.dangerText
                        : (input.activeFocus ? Theme.accent : Theme.textMuted)
                    Behavior on color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                    }
                }

                AnimatedTextInput {
                    id: input
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    textColor: Theme.text
                    cursorColor: Theme.accent
                    soundEnabled: root.soundEnabled
                    typeToSearch: root.typeToSearch
                    readOnly: root.readOnly
                    enabled: root.enabled
                    echoMode: root.password ? TextInput.Password : TextInput.Normal
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    clip: true
                    onAccepted: root.accepted()
                    Keys.onEscapePressed: (event) => {
                        root.escapePressed();
                        event.accepted = true;
                    }

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: root.placeholder
                        font: input.font
                        color: Theme.textMuted
                        opacity: (input.text.length === 0 && input.preeditText === "") ? 1.0 : 0.0
                        visible: opacity > 0.01
                        elide: Text.ElideRight
                        Behavior on opacity {
                            enabled: !Theme.reduceMotion
                            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                        }
                    }
                }

                Item {
                    visible: opacity > 0.01
                    opacity: (root.clearable && !root.readOnly && input.composedText.length > 0) ? 1.0 : 0.0
                    width: (root.clearable && !root.readOnly && input.composedText.length > 0) ? 18 : 0
                    height: 18
                    clip: true
                    scale: clearMouse.pressed ? 0.85 : 1.0

                    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "close"
                        iconSize: 11
                        color: clearMouse.containsMouse ? Theme.text : Theme.textMuted
                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 120 } }
                    }

                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        enabled: root.clearable && !root.readOnly && input.composedText.length > 0 && root.enabled
                        hoverEnabled: enabled
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            root.clear();
                            input.forceActiveFocus();
                        }
                    }
                }
            }
        }
    }

    Text {
        visible: root.errorText !== ""
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        text: root.errorText
        color: Theme.dangerText
        font.family: Theme.fontSans
        font.pixelSize: 11
        wrapMode: Text.WordWrap
    }
}
