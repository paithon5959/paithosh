import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 780
    implicitHeight: 560

    readonly property bool isBusy: moduleService ? moduleService.busy : false
    readonly property bool hasOverlay: moduleService ? moduleService.overlayVisible : false
    readonly property bool isPinned: moduleService ? moduleService.pinned : false
    readonly property string targetLang: moduleService ? moduleService.targetLang : "vi"
    readonly property string ocrLangs: moduleService ? moduleService.ocrLangs : "eng+vie"
    readonly property int autoRefreshMs: moduleService ? moduleService.autoRefreshMs : 2000
    readonly property real overlayOpacity: moduleService ? moduleService.overlayOpacity : 0.94
    readonly property string lastError: moduleService ? moduleService.lastError : ""
    readonly property var historyList: moduleService ? moduleService.history : []

    readonly property var targetLangOptions: [
        { value: "vi", label: "Vietnamese" },
        { value: "en", label: "English" },
        { value: "ja", label: "Japanese" },
        { value: "ko", label: "Korean" },
        { value: "zh-CN", label: "Chinese (Simplified)" },
        { value: "fr", label: "French" },
        { value: "de", label: "German" },
        { value: "es", label: "Spanish" }
    ]

    readonly property var ocrLangOptions: [
        { value: "eng+vie", label: "English + Vietnamese" },
        { value: "eng", label: "English" },
        { value: "vie", label: "Vietnamese" },
        { value: "jpn+eng", label: "Japanese + English" },
        { value: "kor+eng", label: "Korean + English" },
        { value: "chi_sim+eng", label: "Chinese + English" }
    ]

    Keys.onEscapePressed: function(event) {
        if (!root.moduleService) return;
        if (root.isBusy) {
            root.moduleService.cancelCapture();
            event.accepted = true;
        } else if (root.hasOverlay) {
            root.moduleService.dismissOverlay();
            event.accepted = true;
        }
    }

    Keys.onPressed: function(event) {
        if (!root.moduleService || root.isBusy) return;
        const mods = event.modifiers & ~Qt.KeypadModifier;
        if (mods !== Qt.NoModifier && mods !== Qt.ControlModifier) return;
        if (event.key === Qt.Key_R) {
            root.moduleService.captureRegion();
            event.accepted = true;
        } else if (event.key === Qt.Key_S) {
            root.moduleService.captureScreen();
            event.accepted = true;
        } else if (event.key === Qt.Key_E) {
            root.moduleService.extractTextOnly();
            event.accepted = true;
        }
    }

    component ActionTile: Rectangle {
        id: tile
        property string title: ""
        property string subtitle: ""
        property string iconName: "globe"
        property string shortcutHint: ""
        property bool primary: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 84
        radius: 12
        clip: true
        color: tile.primary
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, tileMouse.containsMouse ? 0.22 : 0.14)
            : (tileMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
        border.width: tile.primary ? 1.5 : 1
        border.color: tile.primary
            ? Theme.accent
            : (tileMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
        opacity: root.isBusy ? 0.55 : 1.0
        scale: tileMouse.pressed ? 0.96 : 1.0

        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 10
                color: tile.primary ? Theme.accent : Theme.surfaceRaised

                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: tile.iconName
                    iconSize: 18
                    color: tile.primary ? Theme.accentFg : Theme.text
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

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

                    Rectangle {
                        visible: tile.shortcutHint !== ""
                        implicitWidth: hintText.implicitWidth + 10
                        implicitHeight: 18
                        radius: 5
                        color: tile.primary ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : Theme.surfaceRaised
                        border.width: 1
                        border.color: tile.primary ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle

                        Text {
                            id: hintText
                            anchors.centerIn: parent
                            text: tile.shortcutHint
                            color: tile.primary ? Theme.accent : Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: tile.subtitle
                    color: Theme.textMuted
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
            enabled: !root.isBusy
            onClicked: tile.triggered()
        }
    }

    Flickable {
        id: scrollArea
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 32
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 16

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    width: 34
                    height: 34
                    radius: 17
                    color: Theme.accent

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "globe"
                        iconSize: 17
                        color: Theme.accentFg
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Screen Translator"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.isBusy
                            ? "Capturing and translating text..."
                            : (root.isPinned ? "Live region overlay active" : "Capture any area to extract or translate text in place")
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                UI.Button {
                    visible: root.isBusy
                    text: "Cancel"
                    iconName: "close"
                    variant: "danger"
                    onClicked: if (root.moduleService) root.moduleService.cancelCapture()
                }

                UI.Button {
                    visible: root.hasOverlay && !root.isBusy
                    text: "Hide Overlay"
                    iconName: "eye-off"
                    variant: "danger"
                    onClicked: if (root.moduleService) root.moduleService.dismissOverlay()
                }
            }

            // Error banner (only shown on real fault)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: errRow.implicitHeight + 16
                radius: 10
                clip: true
                visible: root.lastError !== ""
                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
                border.width: 1
                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)

                RowLayout {
                    id: errRow
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    SvgIcon {
                        sourceName: "close"
                        iconSize: 14
                        color: Theme.dangerText
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.lastError
                        color: Theme.dangerText
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Quick Capture Actions (Presets-first)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ActionTile {
                    title: "Translate Region"
                    subtitle: "Select area & overlay"
                    iconName: "globe"
                    shortcutHint: "R"
                    primary: true
                    onTriggered: if (root.moduleService) root.moduleService.captureRegion()
                }

                ActionTile {
                    title: "Translate Screen"
                    subtitle: "Full display overlay"
                    iconName: "monitor"
                    shortcutHint: "S"
                    onTriggered: if (root.moduleService) root.moduleService.captureScreen()
                }

                ActionTile {
                    title: "Extract Text"
                    subtitle: "Copy OCR to clipboard"
                    iconName: "copy"
                    shortcutHint: "E"
                    onTriggered: if (root.moduleService) root.moduleService.extractTextOnly()
                }
            }

            // Language Settings
            UI.SectionLabel {
                text: "LANGUAGES"
            }

            UI.SettingGroup {
                UI.SettingRow {
                    title: "Target Language"
                    subtitle: "Language used for overlaid translations"

                    UI.Dropdown {
                        options: root.targetLangOptions
                        currentValue: root.targetLang
                        onSelected: function(val) {
                            if (root.moduleService) root.moduleService.setTargetLang(val);
                        }
                    }
                }

                UI.SettingRow {
                    title: "Recognition Language"
                    subtitle: "Script pack used to read text from screen"
                    showDivider: false

                    UI.Dropdown {
                        options: root.ocrLangOptions
                        currentValue: root.ocrLangs
                        onSelected: function(val) {
                            if (root.moduleService) root.moduleService.setOcrLangs(val);
                        }
                    }
                }
            }

            // Advanced Overlay & Live Refresh Tuning (collapsed by default)
            UI.AdvancedSection {
                title: "Overlay & Live Refresh"
                expanded: false

                UI.SettingRow {
                    title: "Auto-Refresh Interval"
                    subtitle: "How often a pinned region checks for screen changes"

                    RowLayout {
                        spacing: 10

                        Text {
                            text: (root.autoRefreshMs / 1000).toFixed(1) + "s"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }

                        UI.Slider {
                            Layout.preferredWidth: 160
                            from: 1000
                            to: 5000
                            stepSize: 500
                            value: root.autoRefreshMs
                            showValue: false
                            onMoved: function(v) {
                                if (root.moduleService) root.moduleService.setAutoRefreshMs(v);
                            }
                        }
                    }
                }

                UI.SettingRow {
                    title: "Overlay Opacity"
                    subtitle: "Background coverage over original text"
                    showDivider: false

                    RowLayout {
                        spacing: 10

                        Text {
                            text: Math.round(root.overlayOpacity * 100) + "%"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }

                        UI.Slider {
                            Layout.preferredWidth: 160
                            from: 0.70
                            to: 1.0
                            stepSize: 0.02
                            value: root.overlayOpacity
                            showValue: false
                            onMoved: function(v) {
                                if (root.moduleService) root.moduleService.setOverlayOpacity(v);
                            }
                        }
                    }
                }
            }

            // Recent Captures
            UI.SectionLabel {
                text: "RECENT CAPTURES"
                visible: root.historyList.length > 0
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.historyList.length > 0

                Repeater {
                    model: root.historyList

                    delegate: Rectangle {
                        id: histRow
                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 10
                        clip: true
                        color: histMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: histMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38) : Theme.borderSubtle
                        scale: histMouse.pressed ? 0.985 : 1.0

                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (histRow.modelData.plainTrans || histRow.modelData.plainOrig || "").replace(/\n+/g, " ")
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (histRow.modelData.time || "") + " • " + (histRow.modelData.count || 0) + " blocks"
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }

                            UI.Button {
                                text: "Copy"
                                iconName: "copy"
                                variant: "subtle"
                                onClicked: if (root.moduleService) root.moduleService.copyText(histRow.modelData.plainTrans || histRow.modelData.plainOrig, "Copied capture")
                            }

                            UI.Button {
                                text: "Show"
                                iconName: "eye"
                                variant: "secondary"
                                onClicked: if (root.moduleService) root.moduleService.reopenHistoryItem(histRow.index)
                            }
                        }

                        MouseArea {
                            id: histMouse
                            anchors.fill: parent
                            z: -1
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.moduleService) root.moduleService.reopenHistoryItem(histRow.index)
                        }
                    }
                }
            }
        }
    }
}
