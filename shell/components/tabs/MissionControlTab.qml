import QtQuick
import QtQuick.Layouts
import Quickshell
import "../.."
import "../../services"
import "../common"
import "../ui" as UI

Item {
    id: root

    required property var shellState

    implicitWidth: 408
    implicitHeight: col.implicitHeight

    readonly property int _pressMs: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))

    component QuickTile: Rectangle {
        id: tile
        required property string iconName
        required property string title
        required property string subtitle
        required property bool active
        property int iconSize: 15
        signal clicked()
        signal rightClicked()

        Layout.fillWidth: true
        height: 54
        radius: 14
        clip: true
        color: {
            if (tileMouse.containsMouse) return tile.active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18) : Theme.cardHover;
            return tile.active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12) : Theme.cardBg;
        }
        border.width: 1
        border.color: {
            if (tile.active) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, tileMouse.containsMouse ? 0.60 : 0.45);
            if (tileMouse.containsMouse) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42);
            return Theme.borderSubtle;
        }
        scale: tileMouse.pressed ? Theme.pressScaleBtn : 1.0

        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: root._pressMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 11
            anchors.rightMargin: 11
            spacing: 10

            Rectangle {
                width: 32
                height: 32
                radius: 10
                color: tile.active ? Theme.accent : Theme.surfaceRaised
                border.width: tile.active ? 0 : 1
                border.color: Theme.borderSubtle
                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: tile.iconName
                    iconSize: tile.iconSize
                    color: tile.active ? Theme.accentFg : Theme.text
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: tile.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: tile.subtitle
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        MouseArea {
            id: tileMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) tile.rightClicked();
                else tile.clicked();
            }
        }
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: 10

        // 2-Column Quick Toggles (Wi-Fi & Do Not Disturb)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            QuickTile {
                iconName: "wifi"
                title: "Wi-Fi"
                subtitle: NetworkService.activeSsid
                active: NetworkService.wifiEnabled
                onClicked: NetworkService.toggleWifi()
                onRightClicked: root.shellState.openSettingsPage("wifi")
            }

            QuickTile {
                iconName: "moon"
                iconSize: 14
                title: "Do Not Disturb"
                subtitle: NotificationService.dnd ? "On" : "Off"
                active: NotificationService.dnd
                onClicked: NotificationService.dnd = !NotificationService.dnd
            }
        }

        // Weather Banner (click -> 7-day forecast in Dynamic Island)
        Rectangle {
            id: weatherCard
            Layout.fillWidth: true
            height: 62
            radius: 14
            clip: true
            color: weatherMouse.containsMouse ? Theme.cardHover : Theme.cardBg
            border.width: 1
            border.color: weatherMouse.containsMouse
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                : Theme.borderSubtle
            scale: weatherMouse.pressed ? Theme.pressScaleCard : 1.0

            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: root._pressMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                Rectangle {
                    width: 34
                    height: 34
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: WeatherService.conditionIcon
                        iconSize: 18
                        color: Theme.accent.hslSaturation < 0.08 ? Theme.text : Theme.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: WeatherService.locationName
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: WeatherService.conditionText + " • " + WeatherService.windKmh + " km/h"
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    Text {
                        Layout.alignment: Qt.AlignRight
                        text: WeatherService.tempCelsius + "°C"
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }

                    Row {
                        Layout.alignment: Qt.AlignRight
                        spacing: 3

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: "droplet"
                            iconSize: 11
                            color: Theme.textSub
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: WeatherService.humidityPct + "%"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                    }
                }

                SvgIcon {
                    sourceName: "chevron-right"
                    iconSize: 14
                    color: weatherMouse.containsMouse ? Theme.text : Theme.textMuted
                }
            }

            MouseArea {
                id: weatherMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.shellState.openIslandApp("weather", null)
            }
        }

        // MPRIS Media Hero Card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: MediaService.active ? 110 : 0
            radius: 14
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true
            opacity: MediaService.active ? 1.0 : 0.0
            visible: Layout.preferredHeight > 1 || opacity > 0.01

            Behavior on Layout.preferredHeight {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 48
                        height: 48
                        radius: 10
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: MediaService.trackArtUrl
                            fillMode: Image.PreserveAspectCrop
                            visible: MediaService.trackArtUrl !== ""
                        }

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "music"
                            iconSize: 20
                            color: Theme.text
                            visible: MediaService.trackArtUrl === ""
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: MediaService.trackTitle
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: MediaService.trackArtist + (MediaService.trackAlbum !== "" ? " • " + MediaService.trackAlbum : "")
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        UI.Button {
                            variant: "subtle"
                            iconName: "prev"
                            iconSize: 13
                            fixedWidth: 28
                            fixedHeight: 28
                            radius: 9
                            onClicked: MediaService.previous()
                        }
                        UI.Button {
                            variant: MediaService.isPlaying ? "primary" : "secondary"
                            iconName: MediaService.isPlaying ? "pause" : "play"
                            iconSize: 14
                            fixedWidth: 32
                            fixedHeight: 32
                            radius: 10
                            onClicked: MediaService.togglePlay()
                        }
                        UI.Button {
                            variant: "subtle"
                            iconName: "next"
                            iconSize: 13
                            fixedWidth: 28
                            fixedHeight: 28
                            radius: 9
                            onClicked: MediaService.next()
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    UI.ProgressBar {
                        value: MediaService.progress
                        barHeight: 4
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: MediaService.positionText
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: MediaService.lengthText
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }

        // Volume & Brightness Sliders
        Rectangle {
            Layout.fillWidth: true
            height: 82
            radius: 14
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 14
                anchors.topMargin: 10
                anchors.bottomMargin: 10
                spacing: 8

                // Volume Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    UI.Button {
                        variant: "subtle"
                        iconName: (AudioService.muted || AudioService.volumePct === 0) ? "volume-x" : "volume"
                        iconSize: 15
                        fixedWidth: 28
                        fixedHeight: 28
                        radius: 8
                        onClicked: AudioService.toggleMute()
                    }

                    UI.Slider {
                        Layout.fillWidth: true
                        fillSlider: true
                        from: 0
                        to: 100
                        value: AudioService.volumePct
                        unit: "%"
                        onMoved: newVal => AudioService.setVolume(Math.round(newVal), false)
                    }
                }

                // Brightness Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Item {
                        width: 28
                        height: 28
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "sun"
                            iconSize: 15
                            color: Theme.textSub
                        }
                    }

                    UI.Slider {
                        Layout.fillWidth: true
                        fillSlider: true
                        from: 10
                        to: 100
                        value: BrightnessService.brightnessPct
                        unit: "%"
                        onMoved: newVal => BrightnessService.setBrightness(Math.round(newVal), false)
                    }
                }
            }
        }

        // Collapsible Notification Center List
        Rectangle {
            id: notifBox
            readonly property bool hasItems: NotificationService.unreadCount > 0
            Layout.fillWidth: true
            Layout.preferredHeight: hasItems ? Math.min(220, notifHeader.implicitHeight + 32 + notifList.contentHeight) : 0
            radius: 14
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true
            opacity: hasItems ? 1.0 : 0.0
            visible: Layout.preferredHeight > 1 || opacity > 0.01

            Behavior on Layout.preferredHeight {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                RowLayout {
                    id: notifHeader
                    Layout.fillWidth: true

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 6

                        Text {
                            text: "Notifications"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        Rectangle {
                            height: 16
                            width: Math.max(18, notifCountText.implicitWidth + 8)
                            radius: 5
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Text {
                                id: notifCountText
                                anchors.centerIn: parent
                                text: String(NotificationService.unreadCount)
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    UI.Button {
                        variant: "subtle"
                        text: "Clear all"
                        fontSize: 11
                        horizontalPadding: 9
                        verticalPadding: 3
                        fixedHeight: 24
                        radius: 8
                        onClicked: NotificationService.clearAll()
                    }
                }

                ListView {
                    id: notifList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    reuseItems: true
                    spacing: 6
                    boundsBehavior: Flickable.StopAtBounds
                    model: NotificationService.historyList

                    delegate: Item {
                        id: rowWrap
                        required property var modelData
                        property bool removing: false

                        width: notifList.width
                        height: removing ? 0 : 54
                        opacity: removing ? 0.0 : 1.0
                        clip: true

                        Behavior on height { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                        Timer {
                            id: removeDelay
                            interval: Theme.smoothMs
                            repeat: false
                            onTriggered: NotificationService.dismissById(rowWrap.modelData.id)
                        }

                        Rectangle {
                            width: parent.width
                            height: 54
                            x: rowWrap.removing ? 16 : 0
                            radius: 10
                            color: rowHover.hovered ? Theme.cardHover : Theme.cardBg
                            border.width: 1
                            border.color: rowHover.hovered ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle
                            clip: true

                            Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                            Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                            HoverHandler {
                                id: rowHover
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 4

                                        Text {
                                            Layout.maximumWidth: 160
                                            Layout.minimumWidth: 0
                                            text: rowWrap.modelData.appName
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: "• " + rowWrap.modelData.timeText
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: rowWrap.modelData.summary
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        visible: text !== ""
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: rowWrap.modelData.body
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Button {
                                    variant: "subtle"
                                    iconName: "close"
                                    iconSize: 12
                                    fixedWidth: 26
                                    fixedHeight: 26
                                    radius: 8
                                    onClicked: {
                                        if (!rowWrap.removing) {
                                            rowWrap.removing = true;
                                            removeDelay.restart();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
