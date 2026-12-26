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

    readonly property bool hasNotifs: NotificationService.unreadCount > 0

    implicitWidth: hasNotifs ? 720 : 408
    implicitHeight: mainRow.implicitHeight

    readonly property int _pressMs: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))

    SystemClock {
        id: dateClock
        precision: SystemClock.Minutes
    }

    readonly property var _today: dateClock.date || new Date()
    readonly property string _weekdayText: Qt.formatDate(_today, "dddd")
    readonly property string _dateText: Qt.formatDate(_today, "MMM d, yyyy")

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
            cursorShape: Qt.ArrowCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) tile.rightClicked();
                else tile.clicked();
            }
        }
    }

    RowLayout {
        id: mainRow
        width: parent.width
        spacing: root.hasNotifs ? 10 : 0
        clip: true

        Behavior on spacing { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: leftCol
            Layout.preferredWidth: root.hasNotifs ? 380 : 408
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignTop
            spacing: 10

            Behavior on Layout.preferredWidth { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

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

        // 2-Column Context Pair (Weather & Date -> Dynamic Island)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            // Weather Tile (click -> 7-day forecast in Dynamic Island)
            Rectangle {
                id: weatherCard
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                height: 54
                radius: 14
                clip: true
                color: weatherMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                border.width: 1
                border.color: weatherMouse.containsMouse
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                    : Theme.borderSubtle
                scale: weatherMouse.pressed ? Theme.pressScaleBtn : 1.0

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
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: WeatherService.conditionIcon
                            iconSize: 16
                            color: Theme.accent.hslSaturation < 0.08 ? Theme.text : Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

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
                                text: WeatherService.tempCelsius + "°C"
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                font.weight: Font.Bold
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: WeatherService.conditionText
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }

                            Row {
                                spacing: 2

                                SvgIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: "droplet"
                                    iconSize: 10
                                    color: Theme.textSub
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: WeatherService.humidityPct + "%"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    id: weatherMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: root.shellState.openIslandApp("weather", null)
                }
            }

            // Date Tile (click -> Calendar in Dynamic Island)
            Rectangle {
                id: dateCard
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                height: 54
                radius: 14
                clip: true
                color: dateMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                border.width: 1
                border.color: dateMouse.containsMouse
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                    : Theme.borderSubtle
                scale: dateMouse.pressed ? Theme.pressScaleBtn : 1.0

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
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "calendar"
                            iconSize: 15
                            color: Theme.accent.hslSaturation < 0.08 ? Theme.text : Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root._weekdayText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root._dateText
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                MouseArea {
                    id: dateMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: root.shellState.openIslandApp("calendar", null)
                }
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
        }

        // Right Column: Notification Center Panel
        Rectangle {
            id: notifBox
            readonly property bool hasItems: root.hasNotifs
            Layout.fillWidth: false
            Layout.preferredWidth: hasItems ? 330 : 0
            Layout.fillHeight: true
            Layout.minimumHeight: hasItems ? leftCol.implicitHeight : 0
            Layout.preferredHeight: hasItems ? Math.max(leftCol.implicitHeight, 224) : 0
            radius: 16
            color: Theme.surfaceBg
            border.width: hasItems ? 1 : 0
            border.color: Theme.borderSubtle
            clip: true
            opacity: hasItems ? 1.0 : 0.0
            visible: opacity > 0.01 || Layout.preferredWidth > 1

            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on Layout.preferredWidth { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                RowLayout {
                    id: notifHeader
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 2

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

                        Text {
                            id: notifCountText
                            text: String(NotificationService.unreadCount)
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            font.weight: Font.Medium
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
                        opacity: notifBox.hasItems ? 1.0 : 0.0
                        enabled: notifBox.hasItems
                        visible: opacity > 0.01
                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        onClicked: NotificationService.clearAll()
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    ListView {
                        id: notifList
                        anchors.fill: parent
                        clip: true
                        reuseItems: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        model: NotificationService.historyList
                        opacity: notifBox.hasItems ? 1.0 : 0.0
                        visible: opacity > 0.01
                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                        delegate: Item {
                            id: rowWrap
                            required property var modelData
                            property bool removing: false
                            property string _pendingRemoveId: ""

                            function flushPendingRemove() {
                                if (removeDelay.running && _pendingRemoveId !== "") {
                                    removeDelay.stop();
                                    const id = _pendingRemoveId;
                                    _pendingRemoveId = "";
                                    removing = false;
                                    NotificationService.dismissById(id);
                                }
                            }

                            onModelDataChanged: {
                                flushPendingRemove();
                                removing = false;
                            }
                            ListView.onPooled: {
                                flushPendingRemove();
                                removing = false;
                            }
                            ListView.onReused: {
                                flushPendingRemove();
                                removing = false;
                            }
                            Component.onDestruction: flushPendingRemove()

                            width: notifList.width
                            height: removing ? 0 : 64
                            opacity: removing ? 0.0 : 1.0
                            clip: true

                            Behavior on height { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                            Timer {
                                id: removeDelay
                                interval: Theme.smoothMs
                                repeat: false
                                onTriggered: {
                                    const id = rowWrap._pendingRemoveId;
                                    rowWrap._pendingRemoveId = "";
                                    if (id !== "") NotificationService.dismissById(id);
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 64
                                x: rowWrap.removing ? 16 : 0
                                radius: 8
                                color: rowHover.hovered
                                    ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08))
                                    : Theme.surfaceRaised
                                border.width: 1
                                border.color: rowHover.hovered ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38) : Theme.borderSubtle
                                scale: rowTap.pressed ? 0.98 : 1.0
                                clip: true

                                Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: root._pressMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                HoverHandler { id: rowHover }
                                TapHandler {
                                    id: rowTap
                                    onTapped: {
                                        NotificationService.activateNotification(rowWrap.modelData);
                                        root.shellState.closePopovers();
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 4

                                            Text {
                                                Layout.maximumWidth: 160
                                                Layout.minimumWidth: 0
                                                text: rowWrap.modelData.appName
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                text: "• " + rowWrap.modelData.timeText
                                                color: Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                            }
                                        }
                                        Text {
                                            visible: text !== "" && !(rowWrap.modelData.summary === rowWrap.modelData.appName && rowWrap.modelData.body !== "")
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: rowWrap.modelData.summary
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: text !== ""
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: rowWrap.modelData.body
                                            color: rowWrap.modelData.summary === rowWrap.modelData.appName ? Theme.text : Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: rowWrap.modelData.summary === rowWrap.modelData.appName ? 13 : 12
                                            font.weight: rowWrap.modelData.summary === rowWrap.modelData.appName ? Font.Medium : Font.Normal
                                            elide: Text.ElideRight
                                        }
                                    }

                                    UI.Button {
                                        variant: "subtle"
                                        iconName: "close"
                                        iconSize: 12
                                        fixedWidth: 26
                                        fixedHeight: 26
                                        radius: 6
                                        onClicked: {
                                            if (!rowWrap.removing && rowWrap.modelData) {
                                                rowWrap._pendingRemoveId = rowWrap.modelData.id;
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
}
