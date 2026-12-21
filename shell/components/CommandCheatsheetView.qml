import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "common"

Item {
    id: root

    required property var shellState

    readonly property int animFastMs: Math.max(40, Math.round((Theme.reduceMotion ? 70 : 150) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int animPressMs: Math.max(50, Math.round((Theme.reduceMotion ? 80 : 180) / Math.max(0.1, Theme.speedMultiplier)))

    readonly property var groups: [
        { title: "SYSTEM",          cats: ["System"] },
        { title: "AUDIO & DISPLAY", cats: ["Audio", "Display"] },
        { title: "WINDOW",          cats: ["Window"] },
        { title: "TOOLS & APPS",    cats: ["Tools", "Help"] }
    ]

    function commandsFor(cats) {
        const list = CommandPaletteService.commands;
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            if (cats.indexOf(list[i].category) !== -1) out.push(list[i]);
        }
        return out;
    }

    function resetAndFocus() {
        sheetFocus.forceActiveFocus();
        sheetFlick.contentY = 0;
    }

    implicitWidth: 560
    implicitHeight: Math.min(416, headerRow.height + 10 + sheetCol.implicitHeight + footerDivider.height + footerBar.height + 20)
    clip: true

    Behavior on implicitHeight {
        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
    }

    Item {
        id: sheetFocus
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.shellState.closePopovers()
    }

    // Header
    RowLayout {
        id: headerRow
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 30
        spacing: 8

        Rectangle {
            width: 26
            height: 26
            radius: 8
            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            border.width: 1
            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32)

            SvgIcon {
                anchors.centerIn: parent
                sourceName: "terminal"
                iconSize: 14
                color: Theme.accent
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 0

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "Command Palette"
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "Prefix . in Search • Same commands in terminal: paithosh <cmd>"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        Rectangle {
            implicitWidth: badgeText.implicitWidth + 12
            height: 20
            radius: 6
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            Text {
                id: badgeText
                anchors.centerIn: parent
                text: String(CommandPaletteService.commands.length) + " cmds"
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }
    }

    // 2-Column Grouped Cheatsheet Body
    Flickable {
        id: sheetFlick
        anchors.top: headerRow.bottom
        anchors.topMargin: 10
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footerDivider.top
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: sheetCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: sheetCol
            width: sheetFlick.width - (sheetFlick.contentHeight > sheetFlick.height + 2 ? 8 : 0)
            spacing: 10

            Repeater {
                model: root.groups
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        text: modelData.title
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 0.6
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 6
                        rowSpacing: 5

                        Repeater {
                            model: root.commandsFor(modelData.cats)
                            delegate: Rectangle {
                                id: cmdCard
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                height: 38
                                radius: 10
                                clip: true
                                color: cmdMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                border.width: 1
                                border.color: cmdMouse.containsMouse
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                                    : Theme.borderSubtle
                                scale: cmdMouse.pressed ? 0.97 : 1.0

                                Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
                                Behavior on scale {
                                    NumberAnimation {
                                        duration: root.animPressMs
                                        easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                                        easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    // Vim alias keycap
                                    Rectangle {
                                        implicitWidth: Math.max(30, aliasTxt.implicitWidth + 10)
                                        height: 22
                                        radius: 6
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        Text {
                                            id: aliasTxt
                                            anchors.centerIn: parent
                                            text: "." + (cmdCard.modelData.alias || cmdCard.modelData.name)
                                            color: Theme.accent
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 0

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 4

                                            Text {
                                                Layout.fillWidth: cmdCard.modelData.argHint === ""
                                                Layout.minimumWidth: 0
                                                text: "." + cmdCard.modelData.name
                                                color: Theme.text
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                visible: cmdCard.modelData.argHint !== ""
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: cmdCard.modelData.argHint
                                                color: Theme.textMuted
                                                opacity: 0.7
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: cmdCard.modelData.desc
                                            color: Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                MouseArea {
                                    id: cmdMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (cmdCard.modelData.name === "cmd") {
                                            root.shellState.closePopovers();
                                            return;
                                        }
                                        if (cmdCard.modelData.argHint && cmdCard.modelData.argHint.startsWith("<")) {
                                            root.shellState.togglePopover("search", CompositorService.focusedScreen());
                                            root.shellState.searchQuery = "." + cmdCard.modelData.name + " ";
                                            return;
                                        }
                                        CommandPaletteService.execute({
                                            name: cmdCard.modelData.name,
                                            argStr: "",
                                            isPort: false
                                        }, root.shellState);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Minimal 4px scrollbar
        Rectangle {
            visible: sheetFlick.contentHeight > sheetFlick.height + 2
            anchors.right: parent.right
            anchors.rightMargin: 1
            width: 4
            radius: 2
            y: sheetFlick.visibleArea.yPosition * sheetFlick.height
            height: Math.max(24, sheetFlick.visibleArea.heightRatio * sheetFlick.height)
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, sheetFlick.moving ? 0.34 : 0.18)
            Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
        }
    }

    Rectangle {
        id: footerDivider
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footerBar.top
        anchors.bottomMargin: 8
        height: 1
        color: Theme.borderSubtle
    }

    RowLayout {
        id: footerBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        height: 20
        spacing: 12

        Text {
            text: "Click any command to run"
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: 10
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            spacing: 5
            Rectangle {
                implicitWidth: escTxt.implicitWidth + 10
                height: 18
                radius: 5
                color: Theme.surfaceRaised
                border.width: 1
                border.color: Theme.borderSubtle
                Text {
                    id: escTxt
                    anchors.centerIn: parent
                    text: "ESC"
                    color: Theme.textSub
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                }
            }
            Text {
                text: "Close"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 10
            }
        }
    }
}
