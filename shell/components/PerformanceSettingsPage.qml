import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 10

    property var shellState: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    function isSpotlightActive() {
        return root.spotlightActive;
    }

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SectionLabel: UI.SectionLabel {
        spotlightDimmed: root.spotlightActive && !root.pageMatchesQuery
    }

    component PresetCard: UI.LargeButton {
        property string searchKeywords: ""
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component SettingGroup: UI.SettingGroup {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    SectionLabel { text: "Power mode" }
    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: [
                { key: "power-saver", title: "Power save", subtitle: "Lower clock & power draw", icon: "shield", kw: "power mode save saver battery eco low power" },
                { key: "balanced", title: "Balanced", subtitle: "Adaptive speed & efficiency", icon: "gauge", kw: "power mode balanced default normal adaptive" },
                { key: "performance", title: "Performance", subtitle: "Maximum CPU & thermal headroom", icon: "bolt", kw: "power mode performance turbo boost high cpu" }
            ]
            delegate: PresetCard {
                required property var modelData
                title: modelData.title
                subtitle: modelData.subtitle
                iconName: modelData.icon
                searchKeywords: modelData.kw
                active: PowerService.powerProfileKey === modelData.key
                badge: active ? "Active" : ((modelData.key === "performance" && !PowerService.hasPerformanceProfile) ? "Unavailable" : "")
                enabled: PowerService.powerProfilesAvailable
                    && (modelData.key !== "performance" || PowerService.hasPerformanceProfile)
                onTriggered: PowerService.setPowerProfile(modelData.key)
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: perfProfileCol.implicitHeight + 22
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true

        ColumnLayout {
            id: perfProfileCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: PowerService.powerProfileInfo.summary
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
            }

            Repeater {
                model: 3
                delegate: RowLayout {
                    required property int index
                    readonly property var metric: PowerService.powerProfileInfo.metrics[index]
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        Layout.preferredWidth: 96
                        text: metric.label
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 5
                        radius: 2.5
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10)
                        clip: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: Math.max(5, parent.width * metric.ratio)
                            radius: 2.5
                            color: Theme.accent
                            Behavior on width { NumberAnimation { duration: Theme.reduceMotion ? 80 : Theme.smoothMs; easing.type: Easing.OutCubic } }
                        }
                    }

                    Text {
                        Layout.preferredWidth: 72
                        horizontalAlignment: Text.AlignRight
                        text: metric.tag
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
    SectionLabel { text: "Shell optimization" }
    SettingGroup {
        SettingRow {
            showDivider: true
            iconName: "bolt"
            title: "Reduce motion~"
            subtitle: "hacky way to increase performance"
            searchKeywords: "reduce motion performance fps lag smooth blur shadow gooey animations potato pc"
            CtrlSwitch {
                checked: Theme.reduceMotion
                onToggled: (v) => root.shellState.setReduceMotion(v)
            }
        }
        SettingRow {
            showDivider: Boolean(root.shellState && root.shellState.blatantOptimization)
            iconName: "cpu"
            title: "Blatant optimization"
            subtitle: "Suspend Paithosh shell during fullscreen apps or games, then restore automatically"
            searchKeywords: "blatant optimization performance game gaming fullscreen exe suspend kill shell ram cpu fps"
            CtrlSwitch {
                checked: root.shellState ? root.shellState.blatantOptimization : false
                onToggled: (v) => {
                    if (root.shellState) root.shellState.blatantOptimization = v;
                }
            }
        }
        Item {
            readonly property bool blatantOn: Boolean(root.shellState && root.shellState.blatantOptimization)
            Layout.fillWidth: true
            Layout.preferredHeight: blatantOn ? keepSvcRow.implicitHeight : 0
            opacity: blatantOn ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true

            Behavior on Layout.preferredHeight {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            SettingRow {
                id: keepSvcRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                showDivider: false
                iconName: "layers"
                title: "Keep service running"
                subtitle: "Hide shell interface only while keeping keybinds and background services active"
                searchKeywords: "keep service running keybind blatant optimization background headless shell ui"
                CtrlSwitch {
                    checked: root.shellState ? root.shellState.blatantOptKeepServices : false
                    onToggled: (v) => {
                        if (root.shellState) root.shellState.blatantOptKeepServices = v;
                    }
                }
            }
        }
    }
    Rectangle {
        id: blatantWarnCard
        readonly property bool blatantOn: Boolean(root.shellState && root.shellState.blatantOptimization)
        Layout.fillWidth: true
        Layout.preferredHeight: blatantOn ? (blatantWarnRow.implicitHeight + 24) : 0
        opacity: blatantOn ? 1.0 : 0.0
        visible: opacity > 0.01
        radius: 12
        clip: true
        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.10)
        border.width: 1
        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.35)

        Behavior on Layout.preferredHeight {
            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
        }

        RowLayout {
            id: blatantWarnRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10

            SvgIcon {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
                sourceName: "alert-triangle"
                iconSize: 14
                color: Theme.warn
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.WordWrap
                text: (root.shellState && root.shellState.blatantOptKeepServices)
                    ? "Shell interface will hide while a game or fullscreen app is active, keeping keybinds and background services running."
                    : ((root.shellState && !root.shellState.blatantOptSupervisorReady)
                        ? "Re-login is required to activate Blatant optimization with the updated session supervisor."
                        : "Dynamic Island and shell overlays will temporarily disappear while a game or fullscreen app is active, and restore automatically once it closes.")
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                lineHeight: 1.4
            }
        }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: perfNoteRow.implicitHeight + 24
        radius: 12
        clip: true
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle

        RowLayout {
            id: perfNoteRow
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SvgIcon {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
                sourceName: "info"
                iconSize: 14
                color: Theme.textSub
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.WordWrap
                readonly property string baseNote: "To perceive the world at its purest is to strip away the illusion of excess—every superfluous blur, every theatrical bounce, every restless shader is merely noise standing between your eyes and true clarity. By embracing a calmer, smoother, and far more refined stillness, the interface transcends spectacle to become effortless thought. Overall, it increases performance for your potato pc"
                function _corruptNote(src) {
                    if (!Theme.reduceMotion || Math.random() > 0.5) return src;
                    const glyphs = "▓▒░█╬╫┼¤§øæþð¿¡";
                    const jpEchoes = [
                        "私の言語の限界が、私の世界の限界だ。",
                        "素晴らしい日々——あるいは、ただの空と世界。",
                        "存在とは何か。世界はただそこにある。"
                    ];
                    const parts = src.split(". ");
                    for (let i = 0; i < parts.length - 1; ++i) {
                        const r = Math.random();
                        if (r < 0.30) {
                            const bleakSwaps = {
                                "purest": "emptiest",
                                "clarity": "oblivion",
                                "calmer": "colder",
                                "smoother": "hollower",
                                "refined": "fading",
                                "stillness": "void",
                                "effortless": "meaningless",
                                "thought": "silence",
                                "illusion": "truth",
                                "noise": "echoes"
                            };
                            let bleak = parts[i];
                            for (const k in bleakSwaps) {
                                bleak = bleak.replace(new RegExp("\\b" + k + "\\b", "gi"), bleakSwaps[k]);
                            }
                            parts[i] = bleak.split("").reverse().join("");
                        } else if (r < 0.60) {
                            let out = "";
                            for (let j = 0; j < parts[i].length; ++j) {
                                const ch = parts[i][j];
                                out += (ch !== " " && Math.random() < 0.45)
                                    ? glyphs[Math.floor(Math.random() * glyphs.length)]
                                    : ch;
                            }
                            parts[i] = out;
                        } else if (r < 0.85) {
                            parts[i] = jpEchoes[Math.floor(Math.random() * jpEchoes.length)];
                        }
                    }
                    if (Math.random() < 0.25) {
                        const endEchoes = [
                            "世界の果てで、あなたのpotato pcはただ静かに動き続ける",
                            "You don't know, and you never will"
                        ];
                        parts[parts.length - 1] = endEchoes[Math.floor(Math.random() * endEchoes.length)];
                    }
                    return parts.join(". ");
                }
                text: _corruptNote(baseNote)
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                lineHeight: 1.4
            }
        }
    }
}
