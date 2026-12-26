import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property var shellState: null
    property var selectMenu: null
    property var menuRoot: null
    property var layoutHost: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal appearanceChanged()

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

    component AdvancedSection: UI.AdvancedSection {}

    component CtrlSwitch: UI.Toggle {}

    component CtrlSlider: UI.Slider {}

    component CtrlSelect: UI.Dropdown {
        menuRef: root.selectMenu
        menuHost: root.menuRoot
    }

    SectionLabel { text: "Window Layout" }
    GridLayout {
        Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 10
        Repeater {
            model: [
                { id: "tiling", name: "Tiling", desc: "New windows tile automatically and split available space" },
                { id: "floating", name: "Floating", desc: "New windows open floating and centered at their default size" }
            ]
            delegate: UI.LargeButton {
                required property var modelData
                readonly property bool selected: CompositorService.layoutName === modelData.id
                title: modelData.name
                subtitle: modelData.desc
                cardHeight: 98
                wrapSubtitle: true
                active: selected
                onClicked: CompositorService.setLayout(modelData.id)

                Rectangle {
                    width: 64; height: 44; radius: 6; color: Theme.surfaceRaised; clip: true
                    border.width: 1; border.color: selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle

                    Item {
                        anchors.fill: parent
                        visible: modelData.id === "tiling"
                        Rectangle { x: 4; y: 4; width: 26; height: 36; radius: 3; color: Theme.accent; opacity: selected ? 0.95 : 0.78 }
                        Rectangle { x: 33; y: 4; width: 27; height: 17; radius: 3; color: Theme.textSub; opacity: 0.65 }
                        Rectangle { x: 33; y: 24; width: 12; height: 16; radius: 2; color: Theme.textSub; opacity: 0.48 }
                        Rectangle { x: 48; y: 24; width: 12; height: 7; radius: 2; color: Theme.textSub; opacity: 0.34 }
                        Rectangle { x: 48; y: 33; width: 12; height: 7; radius: 2; color: Theme.textSub; opacity: 0.22 }
                    }

                    Item {
                        anchors.fill: parent
                        visible: modelData.id === "floating"
                        Rectangle { x: 6; y: 5; width: 32; height: 22; radius: 3; color: Theme.textSub; opacity: 0.36 }
                        Rectangle {
                            x: 22; y: 15; width: 36; height: 24; radius: 3
                            color: Theme.accent; opacity: selected ? 0.95 : 0.78
                            border.width: 1.5; border.color: Theme.surfaceRaised
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: layoutNoteRow.implicitHeight + 20
        radius: Theme.radiusCard
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true

        RowLayout {
            id: layoutNoteRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            SvgIcon {
                sourceName: "info"
                iconSize: 15
                color: Theme.textSub
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.WordWrap
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 12
                lineHeight: 1.35
                text: "Controls how newly opened windows appear. Existing windows keep their current tiled or floating state, so you can switch freely at any time — or toggle quickly via .layout in Command Palette."
            }
        }
    }

    SectionLabel { text: "Gaps & Borders" }
    GridLayout {
        Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
        PresetCard {
            title: "Compact"
            subtitle: "In 3px • Out 6px • 1px"
            active: CompositorService.gapsIn === 3 && CompositorService.gapsOut === 6
            onTriggered: { CompositorService.setGapsAndBorder(3, 6, 1); root.appearanceChanged(); }
        }
        PresetCard {
            title: "Balanced"
            subtitle: "In 6px • Out 12px • 1px"
            active: CompositorService.gapsIn === 6 && CompositorService.gapsOut === 12
            onTriggered: { CompositorService.setGapsAndBorder(6, 12, 1); root.appearanceChanged(); }
        }
        PresetCard {
            title: "Spacious"
            subtitle: "In 12px • Out 24px • 2px"
            active: CompositorService.gapsIn === 12 && CompositorService.gapsOut === 24
            onTriggered: { CompositorService.setGapsAndBorder(12, 24, 2); root.appearanceChanged(); }
        }
    }

    SettingGroup {
        SettingRow {
            showDivider: false; iconName: "square-rounded"; title: "Active Border Highlight"; subtitle: "Show crisp outline on focused window"
            CtrlSwitch {
                checked: root.shellState ? root.shellState.activeBorderHighlight : (root.layoutHost ? root.layoutHost.activeBorderHighlight : true)
                onToggled: (v) => {
                    if (root.layoutHost) root.layoutHost.activeBorderHighlight = v;
                    if (root.shellState) root.shellState.activeBorderHighlight = v;
                    root.appearanceChanged();
                }
            }
        }
    }

    AdvancedSection {
        subtitle: "Raw inner/outer pixel gaps & border thickness"
        SettingRow {
            showDivider: false; iconName: "grid-gap"; title: "Inner gaps"; subtitle: "Space between tiled windows"
            CtrlSlider { from: 0; to: 32; value: CompositorService.gapsIn; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(v, CompositorService.gapsOut, CompositorService.borderSize); root.appearanceChanged(); } }
        }
        SettingRow {
            iconName: "grid-gap"; title: "Outer gaps"; subtitle: "Margin around screen edges"
            CtrlSlider { from: 0; to: 48; value: CompositorService.gapsOut; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(CompositorService.gapsIn, v, CompositorService.borderSize); root.appearanceChanged(); } }
        }
        SettingRow {
            iconName: "square-rounded"; title: "Border thickness"; subtitle: "Window stroke width"
            CtrlSlider { from: 0; to: 6; value: CompositorService.borderSize; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(CompositorService.gapsIn, CompositorService.gapsOut, v); root.appearanceChanged(); } }
        }
    }

    SectionLabel { text: "Dynamic Island Bar" }
    GridLayout {
        Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
        PresetCard {
            title: "Floating Pill"
            subtitle: "27px radius • 12px offset"
            active: (root.shellState ? root.shellState.islandCornerRadius : (root.layoutHost ? root.layoutHost.islandCornerRadius : "27px (Default)")) === "27px (Default)" && (root.shellState ? root.shellState.topEdgeOffset : (root.layoutHost ? root.layoutHost.topEdgeOffset : true))
            onTriggered: {
                if (root.layoutHost) {
                    root.layoutHost.islandCornerRadius = "27px (Default)";
                    root.layoutHost.topEdgeOffset = true;
                }
                if (root.shellState) {
                    root.shellState.islandCornerRadius = "27px (Default)";
                    root.shellState.topEdgeOffset = true;
                }
            }
        }
        PresetCard {
            title: "Compact Bar"
            subtitle: "12px radius • Flush top"
            active: (root.shellState ? root.shellState.islandCornerRadius : (root.layoutHost ? root.layoutHost.islandCornerRadius : "27px (Default)")) === "12px" && !(root.shellState ? root.shellState.topEdgeOffset : (root.layoutHost ? root.layoutHost.topEdgeOffset : true))
            onTriggered: {
                if (root.layoutHost) {
                    root.layoutHost.islandCornerRadius = "12px";
                    root.layoutHost.topEdgeOffset = false;
                }
                if (root.shellState) {
                    root.shellState.islandCornerRadius = "12px";
                    root.shellState.topEdgeOffset = false;
                }
            }
        }
        PresetCard {
            title: "Stealth Auto"
            subtitle: "18px • Auto-hide active"
            active: (root.shellState ? root.shellState.islandCornerRadius : (root.layoutHost ? root.layoutHost.islandCornerRadius : "27px (Default)")) === "18px" && (root.shellState ? root.shellState.autoHideOnOverlap : false)
            onTriggered: {
                if (root.layoutHost) {
                    root.layoutHost.islandCornerRadius = "18px";
                    root.layoutHost.hideBarFullscreen = true;
                    root.layoutHost.islandAutoHide = true;
                }
                if (root.shellState) {
                    root.shellState.islandCornerRadius = "18px";
                    root.shellState.hideBarFullscreen = true;
                    root.shellState.autoHideOnOverlap = true;
                    root.shellState.dodgeCursor = false;
                }
            }
        }
    }

    SettingGroup {
        SettingRow {
            iconName: "move-vertical"
            title: "Status bar position"
            subtitle: "Place Dynamic Island at the top or bottom edge of the screen"
            CtrlSelect {
                options: ["Top", "Bottom"]
                currentText: (root.shellState ? root.shellState.barPosition : (root.layoutHost ? root.layoutHost.barPosition : "top")) === "bottom" ? "Bottom" : "Top"
                onSelected: (v) => {
                    const pos = (v === "Bottom") ? "bottom" : "top";
                    if (root.layoutHost) root.layoutHost.barPosition = pos;
                    if (root.shellState) root.shellState.barPosition = pos;
                    root.appearanceChanged();
                }
            }
        }
        SettingRow {
            showDivider: false
            iconName: "maximize"
            title: "Behavior"
            subtitle: "Control when Dynamic Island hides on cursor hover (hold Super to interact), fullscreen, or overlap"
            CtrlSelect {
                options: CompositorService.caps.dodgeCursor
                    ? ["Always Show", "Dodge Cursor", "Hide in Fullscreen", "Auto-Hide (Overlap)"]
                    : ["Always Show", "Hide in Fullscreen"]
                currentText: {
                    if (root.shellState) {
                        if (root.shellState.dodgeCursor) return "Dodge Cursor";
                        if (root.shellState.autoHideOnOverlap) return "Auto-Hide (Overlap)";
                        if (root.shellState.hideBarFullscreen) return "Hide in Fullscreen";
                        return "Always Show";
                    }
                    return (root.layoutHost && root.layoutHost.hideBarFullscreen) ? "Hide in Fullscreen" : "Always Show";
                }
                onSelected: (v) => {
                    if (v === "Always Show") {
                        if (root.layoutHost) {
                            root.layoutHost.hideBarFullscreen = false;
                            root.layoutHost.islandAutoHide = false;
                        }
                        if (root.shellState) {
                            root.shellState.hideBarFullscreen = false;
                            root.shellState.autoHideOnOverlap = false;
                            root.shellState.dodgeCursor = false;
                        }
                    } else if (v === "Dodge Cursor") {
                        if (root.layoutHost) {
                            root.layoutHost.hideBarFullscreen = false;
                            root.layoutHost.islandAutoHide = false;
                        }
                        if (root.shellState) {
                            root.shellState.hideBarFullscreen = false;
                            root.shellState.autoHideOnOverlap = false;
                            root.shellState.dodgeCursor = true;
                        }
                    } else if (v === "Hide in Fullscreen") {
                        if (root.layoutHost) {
                            root.layoutHost.hideBarFullscreen = true;
                            root.layoutHost.islandAutoHide = true;
                        }
                        if (root.shellState) {
                            root.shellState.hideBarFullscreen = true;
                            root.shellState.autoHideOnOverlap = false;
                            root.shellState.dodgeCursor = false;
                        }
                    } else {
                        if (root.layoutHost) {
                            root.layoutHost.hideBarFullscreen = true;
                            root.layoutHost.islandAutoHide = true;
                        }
                        if (root.shellState) {
                            root.shellState.hideBarFullscreen = true;
                            root.shellState.autoHideOnOverlap = true;
                            root.shellState.dodgeCursor = false;
                        }
                    }
                    root.appearanceChanged();
                }
            }
        }
        Item {
            id: reserveSpaceWrap
            readonly property bool shown: root.shellState ? (!root.shellState.dodgeCursor && !root.shellState.autoHideOnOverlap) : true
            Layout.fillWidth: true
            Layout.preferredHeight: shown ? reserveSpaceRow.implicitHeight : 0
            clip: true
            opacity: shown ? 1.0 : 0.0
            visible: shown || height > 0.5
            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            SettingRow {
                id: reserveSpaceRow
                anchors.left: parent.left
                anchors.right: parent.right
                iconName: "layout"
                title: "I don't want to hide my window"
                subtitle: "Push tiled windows away from the screen edge so they never overlap Dynamic Island"
                CtrlSwitch {
                    checked: root.shellState ? root.shellState.reserveIslandSpace : false
                    onToggled: (v) => {
                        if (root.shellState) root.shellState.reserveIslandSpace = v;
                        root.appearanceChanged();
                    }
                }
            }
        }
    }

    AdvancedSection {
        subtitle: "Corner radius & screen edge offset"
        SettingRow {
            showDivider: false; iconName: "square-rounded"; title: "Status bar corner radius"; subtitle: "Roundness of Dynamic Island pills"
            CtrlSelect {
                options: ["12px", "18px", "27px (Default)"]
                currentText: root.shellState ? root.shellState.islandCornerRadius : (root.layoutHost ? root.layoutHost.islandCornerRadius : "27px (Default)")
                onSelected: (v) => {
                    if (root.layoutHost) root.layoutHost.islandCornerRadius = v;
                    if (root.shellState) root.shellState.islandCornerRadius = v;
                    root.appearanceChanged();
                }
            }
        }
        SettingRow {
            iconName: "move-vertical"; title: "Screen edge offset"; subtitle: "12px at rest, 16px on hover / Dashboard"
            CtrlSwitch {
                checked: root.shellState ? root.shellState.topEdgeOffset : (root.layoutHost ? root.layoutHost.topEdgeOffset : true)
                onToggled: (v) => {
                    if (root.layoutHost) root.layoutHost.topEdgeOffset = v;
                    if (root.shellState) root.shellState.topEdgeOffset = v;
                    root.appearanceChanged();
                }
            }
        }
    }
}
