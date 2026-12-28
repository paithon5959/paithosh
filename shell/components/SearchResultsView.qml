import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import ".."
import "../services"
import "common"

Item {
    id: root

    required property var shellState

    readonly property string q: shellState.searchQuery.trim()
    readonly property bool isCommandMode: q.startsWith(".")
    readonly property bool isPathMode: q.startsWith("/")
    readonly property bool isNormalMode: !isCommandMode && !isPathMode
    readonly property string cmdText: isCommandMode ? q.slice(1).trim() : ""
    readonly property bool isPortCmd: isCommandMode && /^\d{2,5}$/.test(cmdText)
    readonly property var cmdHits: isCommandMode ? CommandPaletteService.match(cmdText) : []
    readonly property bool hasGhostHint: {
        const raw = shellState.searchQuery;
        if (!raw) return false;
        if (raw.startsWith(".")) return CommandPaletteService.ghostCompletion(raw) !== "";
        if (raw.startsWith("/")) return false;
        return appHits.length > 0 && appHits[0].name
            && appHits[0].name.toLowerCase().startsWith(raw.toLowerCase())
            && appHits[0].name.length > raw.length;
    }
    readonly property var appHits: !isNormalMode ? [] : (q === "" ? AppService.allApps("All", false).slice(0, 4) : AppService.islandAppHits)
    readonly property var settingsHits: (isNormalMode && q !== "") ? SettingsSearchService.islandSettingsHits : []
    readonly property var quickActions: [
        { title: "Files", subtitle: "Open external file manager", icon: "folder", tag: "External", external: true, act: function() { AppService.openExternalFiles(); } },
        { title: "Settings", subtitle: "Open external system control", icon: "settings", tag: "External", external: true, act: function() { AppService.openExternalSettings(); } }
    ]
    readonly property int animFastMs: Math.max(40, Math.round((Theme.reduceMotion ? 70 : 150) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int animPressMs: Math.max(50, Math.round((Theme.reduceMotion ? 80 : 180) / Math.max(0.1, Theme.speedMultiplier)))

    implicitWidth: 460
    implicitHeight: Math.min(416, listCol.implicitHeight + footerDivider.height + footerBar.height + 18)
    clip: true

    Behavior on implicitHeight {
        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
    }

    onQChanged: {
        scrollAnim.stop();
        scrollAnim.to = 0;
        scrollAnim.start();
    }

    Component.onCompleted: {
        AppService.updateIslandSearch(q);
        SettingsSearchService.updateIslandSearch(q);
    }

    function ensureSelectedVisible(item) {
        if (!item) return;
        const pos = item.mapToItem(listCol, 0, 0);
        const top = pos.y;
        const bottom = top + item.height;
        const viewTop = listFlick.contentY;
        const viewBottom = viewTop + listFlick.height;
        let target = viewTop;
        if (top < viewTop) {
            target = Math.max(0, top - 6);
        } else if (bottom > viewBottom) {
            target = Math.min(Math.max(0, listFlick.contentHeight - listFlick.height), bottom - listFlick.height + 6);
        } else {
            return;
        }
        scrollAnim.stop();
        scrollAnim.to = target;
        scrollAnim.start();
    }

    NumberAnimation {
        id: scrollAnim
        target: listFlick
        property: "contentY"
        duration: root.animFastMs
        easing.type: Easing.OutCubic
    }

    component SectionHeader: RowLayout {
        property string label: ""
        property int count: 0
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        spacing: 6

        Text {
            text: parent.label
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 0.6
        }

        Item { Layout.fillWidth: true }

        Rectangle {
            visible: parent.count > 0
            implicitWidth: countText.implicitWidth + 10
            height: 16
            radius: 5
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            Text {
                id: countText
                anchors.centerIn: parent
                text: String(parent.parent.count)
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }
    }

    component KeyHint: RowLayout {
        property string keys: ""
        property string label: ""
        spacing: 5

        Rectangle {
            implicitWidth: keyText.implicitWidth + 10
            height: 18
            radius: 5
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            Text {
                id: keyText
                anchors.centerIn: parent
                text: parent.parent.keys
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }

        Text {
            text: parent.label
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: 10
        }
    }

    component ResultRow: Rectangle {
        id: rowRoot
        property bool selected: false
        property string title: ""
        property string ghostHint: ""
        property bool ghostIsArg: false
        property bool monoTitle: false
        property var highlightRanges: []
        property string subtitle: ""
        property bool warnSubtitle: false
        property string tag: ""
        property string iconName: ""
        property string iconPath: ""

        function _resolveIcon() {
            if (iconName !== "") {
                Qt.callLater(function() {
                    if (rowRoot && rowRoot.iconName !== "") {
                        rowRoot.iconPath = Quickshell.iconPath(rowRoot.iconName, true);
                    }
                });
            } else {
                iconPath = "";
            }
        }
        onIconNameChanged: {
            iconPath = "";
            _resolveIcon();
        }
        Component.onCompleted: _resolveIcon()
        property string fallbackSvg: "settings"
        property bool external: false
        property bool accentIcon: false
        signal activated()

        readonly property bool hovered: rowMouse.containsMouse

        Layout.fillWidth: true
        height: 48
        radius: 14
        clip: true
        color: selected
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            : (hovered ? Theme.cardHover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035))
        border.width: 1
        border.color: selected
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.48)
            : (hovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16) : "transparent")
        scale: rowMouse.pressed ? 0.98 : 1.0

        onSelectedChanged: {
            if (selected) {
                const r = root;
                const rr = rowRoot;
                Qt.callLater(function() { if (r && rr) r.ensureSelectedVisible(rr); });
            }
        }

        Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: root.animPressMs
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Theme.motionEasing
                easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
            }
        }

        // Canonical left accent indicator pill (matches UI.Sidebar active row)
        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 18
            radius: 2
            color: Theme.accent
            opacity: rowRoot.selected ? 1.0 : 0.0
            scale: rowRoot.selected ? 1.0 : 0.5
            visible: opacity > 0.01

            Behavior on opacity { NumberAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.animPressMs
                    easing.type: Theme.reduceMotion ? Easing.OutCubic : Theme.motionEasing
                    easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            Rectangle {
                width: 32
                height: 32
                radius: 10
                clip: true
                color: (rowRoot.selected || rowRoot.accentIcon)
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, rowRoot.selected ? 0.18 : 0.12)
                    : Theme.surfaceRaised
                border.width: 1
                border.color: rowRoot.selected
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.36)
                    : Theme.borderSubtle

                Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }

                IconImage {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    implicitSize: 20
                    mipmap: true
                    source: rowRoot.iconPath
                    visible: rowRoot.iconPath !== ""
                }

                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: rowRoot.fallbackSvg
                    iconSize: 16
                    color: (rowRoot.selected || rowRoot.accentIcon) ? Theme.accent : Theme.textSub
                    visible: rowRoot.iconPath === ""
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
                        Layout.fillWidth: rowRoot.ghostHint === ""
                        Layout.minimumWidth: 0
                        textFormat: (rowRoot.highlightRanges && rowRoot.highlightRanges.length > 0) ? Text.RichText : Text.PlainText
                        text: (rowRoot.highlightRanges && rowRoot.highlightRanges.length > 0)
                            ? SearchService.highlightHtml(rowRoot.title, rowRoot.highlightRanges, Theme.accent)
                            : rowRoot.title
                        color: Theme.text
                        font.family: rowRoot.monoTitle ? Theme.fontMono : Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: rowRoot.ghostHint !== ""
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: rowRoot.ghostHint
                        color: rowRoot.ghostIsArg ? Theme.accent : Theme.textMuted
                        opacity: rowRoot.ghostIsArg ? 0.92 : 0.65
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                Text {
                    visible: rowRoot.subtitle !== ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: rowRoot.subtitle
                    color: rowRoot.warnSubtitle ? Theme.warn : Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                visible: rowRoot.tag !== "" || rowRoot.external
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: badgeRow.implicitWidth + 12
                height: 22
                radius: 6
                color: rowRoot.selected
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                    : Theme.surfaceRaised
                border.width: 1
                border.color: rowRoot.selected
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.34)
                    : Theme.borderSubtle

                Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: badgeRow
                    anchors.centerIn: parent
                    spacing: 5

                    Text {
                        visible: rowRoot.tag !== ""
                        Layout.maximumWidth: 108
                        text: rowRoot.tag
                        color: rowRoot.selected ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        Behavior on color { ColorAnimation { duration: root.animFastMs; easing.type: Easing.OutCubic } }
                    }

                    SvgIcon {
                        visible: rowRoot.external
                        sourceName: "external-link"
                        iconSize: 11
                        color: rowRoot.selected ? Theme.accent : Theme.textMuted
                    }
                }
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: rowRoot.activated()
        }
    }

    Flickable {
        id: listFlick
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footerDivider.top
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: listCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: listCol
            width: listFlick.width - (listFlick.contentHeight > listFlick.height + 2 ? 8 : 0)
            spacing: 4

            SectionHeader {
                visible: root.isCommandMode
                label: root.isPortCmd ? "LOCALHOST" : "COMMANDS"
                count: root.cmdHits.length
            }

            Repeater {
                model: root.cmdHits
                delegate: ResultRow {
                    required property var modelData
                    required property int index
                    selected: root.isCommandMode && index === root.shellState.searchSel
                    title: modelData.isPort ? ("localhost:" + modelData.name) : ("." + modelData.name)
                    ghostHint: modelData.argStr ? modelData.argStr : (modelData.argHint || "")
                    ghostIsArg: Boolean(modelData.argStr && modelData.argStr !== "")
                    monoTitle: true
                    subtitle: modelData.previewDesc || modelData.desc || ""
                    warnSubtitle: Boolean(modelData.argInvalid)
                    tag: modelData.tag || ""
                    fallbackSvg: modelData.icon || "terminal"
                    external: !!modelData.isPort
                    accentIcon: index === root.shellState.searchSel
                    onActivated: CommandPaletteService.execute(modelData, root.shellState)
                }
            }

            ResultRow {
                visible: root.isCommandMode && root.cmdHits.length === 0
                selected: false
                title: "No matching command"
                subtitle: "Try .file ~, .vol 50, .bri +10, .dnd off, .theme nord, .settings sound, or .3000"
                tag: "Prefix ."
                fallbackSvg: "terminal"
            }

            SectionHeader {
                visible: root.isPathMode
                label: "FOLDER"
            }

            ResultRow {
                visible: root.isPathMode
                selected: root.isPathMode && root.shellState.searchSel === 0
                title: root.q === "/" ? "Open ~" : ("Open " + root.q)
                subtitle: "Open in Paithosh Files"
                tag: "Files"
                fallbackSvg: "folder"
                accentIcon: true
                onActivated: {
                    SoundService.play("volume-up.wav", 0.56, false);
                    const target = root.q;
                    AppService.openPath(target, root.shellState);
                }
            }

            SectionHeader {
                visible: root.isNormalMode && root.appHits.length > 0
                label: "APPLICATIONS"
                count: root.appHits.length
            }

            Repeater {
                model: root.appHits
                delegate: ResultRow {
                    required property var modelData
                    required property int index
                    selected: index === root.shellState.searchSel
                    title: modelData.name || ""
                    highlightRanges: modelData.highlightRanges || []
                    subtitle: modelData.category || "Application"
                    tag: modelData.islandApp ? "Paithosh" : ""
                    iconName: modelData.iconName || ""
                    fallbackSvg: modelData.fallbackSvg || "settings"
                    accentIcon: !!modelData.islandApp
                    onActivated: {
                        SoundService.play("volume-up.wav", 0.56, false);
                        AppService.openApp(modelData, root.shellState);
                    }
                }
            }

            SectionHeader {
                visible: root.settingsHits.length > 0
                Layout.topMargin: root.appHits.length > 0 ? 8 : 0
                label: "SETTINGS"
                count: root.settingsHits.length
            }

            Repeater {
                model: root.settingsHits
                delegate: ResultRow {
                    required property var modelData
                    required property int index
                    selected: (root.appHits.length + index) === root.shellState.searchSel
                    title: modelData.title || ""
                    highlightRanges: modelData.highlightRanges || []
                    subtitle: modelData.subtitle || ""
                    tag: modelData.pageLabel || ""
                    fallbackSvg: modelData.icon || "settings"
                    accentIcon: true
                    onActivated: {
                        SoundService.play("volume-up.wav", 0.56, false);
                        const targetPage = modelData.page;
                        const targetQuery = root.q;
                        root.shellState.settingsSpotlight = targetQuery;
                        root.shellState.settingsPage = targetPage;
                        root.shellState.openIslandApp("settings", null);
                    }
                }
            }

            SectionHeader {
                visible: root.isNormalMode
                Layout.topMargin: (root.appHits.length > 0 || root.settingsHits.length > 0) ? 8 : 0
                label: "QUICK ACTIONS"
                count: root.quickActions.length
            }

            Repeater {
                model: root.isNormalMode ? root.quickActions : []
                delegate: ResultRow {
                    required property var modelData
                    required property int index
                    selected: (root.appHits.length + root.settingsHits.length + index) === root.shellState.searchSel
                    title: modelData.title
                    subtitle: modelData.subtitle
                    tag: modelData.tag
                    fallbackSvg: modelData.icon
                    external: modelData.external
                    onActivated: {
                        SoundService.play("volume-up.wav", 0.56, false);
                        root.shellState.closePopovers();
                        modelData.act();
                    }
                }
            }

            SectionHeader {
                visible: root.isNormalMode && root.q !== ""
                Layout.topMargin: 8
                label: "WEB SEARCH"
            }

            ResultRow {
                visible: root.isNormalMode && root.q !== ""
                selected: (root.appHits.length + root.settingsHits.length + 2) === root.shellState.searchSel
                title: "Search Google for “" + root.q + "”"
                subtitle: "Open in default browser"
                tag: "Web"
                fallbackSvg: "globe"
                external: true
                onActivated: {
                    SoundService.playBubblePop();
                    const query = root.q;
                    root.shellState.closePopovers();
                    AppService.searchWeb(query);
                }
            }
        }

        // Minimal 4px scrollbar (visible only when content overflows)
        Rectangle {
            visible: listFlick.contentHeight > listFlick.height + 2
            anchors.right: parent.right
            anchors.rightMargin: 1
            width: 4
            radius: 2
            y: listFlick.visibleArea.yPosition * listFlick.height
            height: Math.max(24, listFlick.visibleArea.heightRatio * listFlick.height)
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, listFlick.moving ? 0.34 : 0.18)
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

    // Compact keyboard hint strip (mono keycaps + sans labels)
    RowLayout {
        id: footerBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        height: 20
        spacing: 12

        KeyHint { keys: "↑↓"; label: "Navigate" }
        KeyHint { keys: "↵"; label: root.isCommandMode ? "Run" : "Open" }
        KeyHint {
            visible: root.hasGhostHint
            keys: "Tab"
            label: "Complete"
        }

        Item { Layout.fillWidth: true }

        KeyHint { keys: "ESC"; label: "Close" }
    }
}
