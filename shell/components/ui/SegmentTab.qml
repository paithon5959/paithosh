import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    // Array of string OR { value (or id/key), label (or text), iconName (or icon), tag, enabled }
    property var options: []
    property var currentValue: ""
    property int tabHeight: Theme.segmentHeight
    radius: Theme.radiusControl + 1
    property int trackPadding: 2
    property int segmentSpacing: 0
    property int fontSize: 12
    property int iconSize: 13
    property bool accentThumb: false
    property bool hideIconsWhenNarrow: true

    signal selected(var value, string label)

    function _optValue(opt) {
        if (opt !== null && typeof opt === "object") {
            if (opt.value !== undefined) return opt.value;
            if (opt.id !== undefined) return opt.id;
            if (opt.key !== undefined) return opt.key;
            if (opt.label !== undefined) return opt.label;
            return "";
        }
        return opt;
    }

    function _optLabel(opt) {
        if (opt !== null && typeof opt === "object") {
            if (opt.label !== undefined) return String(opt.label);
            if (opt.text !== undefined) return String(opt.text);
            return String(_optValue(opt));
        }
        return String(opt === undefined || opt === null ? "" : opt);
    }

    function _optIcon(opt) {
        if (opt !== null && typeof opt === "object") {
            if (opt.iconName !== undefined) return String(opt.iconName);
            if (opt.icon !== undefined) return String(opt.icon);
        }
        return "";
    }

    function _optTag(opt) {
        if (opt !== null && typeof opt === "object" && opt.tag !== undefined) {
            return String(opt.tag);
        }
        return "";
    }

    function _optEnabled(opt) {
        if (opt !== null && typeof opt === "object" && opt.enabled !== undefined) {
            return Boolean(opt.enabled);
        }
        return true;
    }

    readonly property var _list: options || []
    readonly property int _count: _list.length
    readonly property int activeIndex: {
        const arr = _list;
        for (let i = 0; i < arr.length; ++i) {
            if (_optValue(arr[i]) === currentValue) return i;
        }
        return -1;
    }
    readonly property real _innerWidth: Math.max(0, width - trackPadding * 2 - Math.max(0, _count - 1) * segmentSpacing)
    readonly property real _cellWidth: _count > 0 ? (_innerWidth / _count) : 0

    function _stepTab(delta) {
        const arr = root._list;
        if (!arr || arr.length === 0) return;
        let idx = root.activeIndex;
        for (let step = 0; step < arr.length; ++step) {
            idx = idx < 0 ? (delta > 0 ? 0 : arr.length - 1) : ((idx + delta + arr.length) % arr.length);
            if (root._optEnabled(arr[idx])) {
                root.selected(root._optValue(arr[idx]), root._optLabel(arr[idx]));
                return;
            }
        }
    }

    implicitWidth: Math.max(120, _count * 84 + trackPadding * 2)
    implicitHeight: tabHeight
    height: tabHeight
    color: Theme.cardBg
    border.width: 1
    border.color: Theme.borderSubtle
    opacity: enabled ? 1.0 : 0.42
    clip: true
    activeFocusOnTab: root.enabled && root._count > 0

    Keys.onLeftPressed: (event) => {
        if (root.enabled) {
            root._stepTab(-1);
            event.accepted = true;
        }
    }
    Keys.onRightPressed: (event) => {
        if (root.enabled) {
            root._stepTab(1);
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: (event) => {
        if (root.enabled) {
            root._stepTab(1);
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled && root.activeIndex >= 0 && root.activeIndex < root._count) {
            const it = root._list[root.activeIndex];
            if (root._optEnabled(it)) root.selected(root._optValue(it), root._optLabel(it));
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled && root.activeIndex >= 0 && root.activeIndex < root._count) {
            const it = root._list[root.activeIndex];
            if (root._optEnabled(it)) root.selected(root._optValue(it), root._optLabel(it));
            event.accepted = true;
        }
    }

    // Sliding active thumb (1:1 synced with segment grid)
    Rectangle {
        id: thumb
        visible: root.activeIndex >= 0 && root._count > 0
        y: root.trackPadding
        x: root.trackPadding + Math.max(0, root.activeIndex) * (root._cellWidth + root.segmentSpacing)
        width: root._cellWidth
        height: Math.max(0, parent.height - root.trackPadding * 2)
        radius: Math.max(4, root.radius - root.trackPadding)
        color: Theme.surfaceRaised
        border.width: 1
        border.color: root.accentThumb
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
            : Theme.borderSubtle

        Behavior on x {
            NumberAnimation {
                duration: Theme.springMs
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.reduceMotion ? 0.0 : 0.75
            }
        }
        Behavior on border.color {
            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: root.trackPadding
        spacing: root.segmentSpacing

        Repeater {
            model: root._list

            delegate: Item {
                id: tabItem
                required property var modelData
                required property int index

                readonly property var optVal: root._optValue(modelData)
                readonly property string optLbl: root._optLabel(modelData)
                readonly property string optIcon: root._optIcon(modelData)
                readonly property string optTag: root._optTag(modelData)
                readonly property bool optEnabled: root._optEnabled(modelData)
                readonly property bool isSel: root.activeIndex === index

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                clip: true
                opacity: optEnabled ? 1.0 : 0.38
                scale: (root.enabled && optEnabled && tabMouse.pressed) ? Theme.pressScaleBtn : 1.0

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.hoverMs
                        easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                        easing.overshoot: Theme.springOvershoot
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: Math.max(4, root.radius - root.trackPadding)
                    color: (!tabItem.isSel && root.enabled && tabItem.optEnabled && tabMouse.containsMouse)
                        ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                        : "transparent"

                    Behavior on color {
                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                    }
                }

                RowLayout {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, Math.max(0, parent.width - 10))
                    spacing: 6

                    SvgIcon {
                        visible: tabItem.optIcon !== "" && (!root.hideIconsWhenNarrow || tabItem.width >= 88)
                        sourceName: tabItem.optIcon
                        iconSize: root.iconSize
                        color: tabItem.isSel
                            ? (root.accentThumb ? Theme.accent : Theme.text)
                            : (tabMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                        Layout.alignment: Qt.AlignVCenter

                        Behavior on color {
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }
                    }

                    Text {
                        Layout.minimumWidth: 0
                        Layout.fillWidth: implicitWidth > (tabItem.width - 14)
                        horizontalAlignment: Text.AlignHCenter
                        text: tabItem.optLbl
                        color: (tabItem.isSel || tabMouse.containsMouse) ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: root.fontSize
                        font.weight: tabItem.isSel ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight

                        Behavior on color {
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }
                    }

                    Rectangle {
                        visible: tabItem.optTag !== "" && (!root.hideIconsWhenNarrow || tabItem.width >= 112)
                        radius: 5
                        implicitWidth: tagLbl.implicitWidth + 8
                        implicitHeight: 16
                        color: tabItem.isSel
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                            : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                        border.width: 1
                        border.color: tabItem.isSel
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                            : Theme.borderSubtle

                        Text {
                            id: tagLbl
                            anchors.centerIn: parent
                            text: tabItem.optTag
                            color: tabItem.isSel ? Theme.accent : Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                        }
                    }
                }

                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    enabled: root.enabled && tabItem.optEnabled
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: root.selected(tabItem.optVal, tabItem.optLbl)
                }
            }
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
