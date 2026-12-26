import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Item {
    id: root

    property string mode: "dropdown" // "dropdown" | "chips"
    property var options: [] // Array of string or { value, label, iconName }
    property var selectedValues: []
    property string placeholder: "Select options..."
    property int maxVisibleLabels: 2
    property var menuRef: null
    property var menuHost: null
    property int maxMenuHeight: 260
    property int minMenuWidth: 210

    signal selectionChanged(var values)

    property var _ownedMenu: null
    property var _localValues: []

    Component.onCompleted: _localValues = Array.isArray(root.selectedValues) ? root.selectedValues.slice() : []
    onSelectedValuesChanged: _localValues = Array.isArray(root.selectedValues) ? root.selectedValues.slice() : []

    function _optValue(opt) {
        if (opt !== null && typeof opt === "object") {
            return opt.value !== undefined ? opt.value : (opt.label !== undefined ? opt.label : "");
        }
        return opt;
    }

    function _optLabel(opt) {
        if (opt !== null && typeof opt === "object") {
            return String(opt.label !== undefined ? opt.label : (opt.text !== undefined ? opt.text : _optValue(opt)));
        }
        return String(opt === undefined || opt === null ? "" : opt);
    }

    function _isSelected(val) {
        const cur = root._localValues || [];
        for (let i = 0; i < cur.length; ++i) {
            if (cur[i] === val) return true;
        }
        return false;
    }

    function toggleValue(val) {
        const cur = root._localValues || [];
        const next = [];
        let found = false;
        for (let i = 0; i < cur.length; ++i) {
            if (cur[i] === val) {
                found = true;
            } else {
                next.push(cur[i]);
            }
        }
        if (!found) next.push(val);
        root._localValues = next;
        root.selectionChanged(next);
        if (root.mode === "dropdown") {
            const menu = root._activeMenu();
            if (menu && menu.isOpen) {
                menu.updateItems(root._buildMenuItems());
            }
        }
    }

    function _openMenu() {
        const menu = root._ensureMenu();
        if (!menu) return;
        const host = menu.parent || root._resolveHost();
        const mw = Math.max(root.minMenuWidth, root.width);
        const pt = root.mapToItem(host, root.width - mw, root.height + 4);
        menu.menuWidth = mw;
        menu.openAt(pt.x, pt.y, root._buildMenuItems(), {
            anchorHeight: root.height,
            gap: 4,
            maxHeight: root.maxMenuHeight,
            alignRight: true
        });
    }

    function _resolveHost() {
        if (menuHost) return menuHost;
        let p = root.parent;
        let top = root;
        while (p) {
            if (p.width > 0 && p.height > 0) top = p;
            p = p.parent;
        }
        return top;
    }

    function _activeMenu() {
        if (menuRef) return menuRef;
        return _ownedMenu;
    }

    function _ensureMenu() {
        if (menuRef) return menuRef;
        const host = _resolveHost();
        if (_ownedMenu && _ownedMenu.parent === host) return _ownedMenu;
        if (_ownedMenu) {
            _ownedMenu.destroy();
            _ownedMenu = null;
        }
        const comp = Qt.createComponent("../common/ContextMenu.qml");
        if (comp.status === Component.Ready) {
            _ownedMenu = comp.createObject(host, { z: 250 });
        }
        return _ownedMenu;
    }

    function _buildMenuItems() {
        const arr = root.options || [];
        const out = [];
        for (let i = 0; i < arr.length; ++i) {
            const raw = arr[i];
            const val = _optValue(raw);
            const lbl = _optLabel(raw);
            const icon = (raw !== null && typeof raw === "object" && raw.iconName) ? String(raw.iconName) : "";
            out.push({
                text: lbl,
                iconName: icon,
                checked: root._isSelected(val),
                checkStyle: "tickbox",
                keepOpen: true,
                action: function() {
                    root.toggleValue(val);
                }
            });
        }
        return out;
    }

    readonly property string summaryText: {
        const arr = root.options || [];
        const labels = [];
        for (let i = 0; i < arr.length; ++i) {
            const val = _optValue(arr[i]);
            if (_isSelected(val)) labels.push(_optLabel(arr[i]));
        }
        if (labels.length === 0) return root.placeholder;
        if (labels.length <= root.maxVisibleLabels) return labels.join(", ");
        return labels.length + " selected";
    }

    readonly property int selectedCount: {
        const arr = root._localValues || [];
        return arr.length;
    }

    Component.onDestruction: {
        if (_ownedMenu) {
            _ownedMenu.destroy();
            _ownedMenu = null;
        }
    }

    implicitHeight: mode === "chips" ? Math.max(28, chipsFlow.implicitHeight) : Theme.controlHeight
    implicitWidth: mode === "chips" ? chipsFlow.implicitWidth : Math.max(150, summaryLbl.implicitWidth + (selectedCount > 0 ? 58 : 34))
    opacity: enabled ? 1.0 : 0.38
    activeFocusOnTab: root.enabled && root.mode !== "chips"

    Keys.onSpacePressed: (event) => {
        if (root.enabled && root.mode !== "chips") {
            root._openMenu();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled && root.mode !== "chips") {
            root._openMenu();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled && root.mode !== "chips") {
            root._openMenu();
            event.accepted = true;
        }
    }

    // Mode 1: Dropdown trigger with multi-select tickbox menu
    Rectangle {
        id: dropBox
        visible: root.mode !== "chips"
        anchors.fill: parent
        radius: Theme.radiusControl
        clip: true
        color: (root.enabled && dropMouse.containsMouse) ? Theme.cardHover : Theme.surfaceRaised
        border.width: 1
        border.color: (root.enabled && dropMouse.containsMouse)
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
            : Theme.borderSubtle
        scale: (root.enabled && dropMouse.pressed) ? 0.96 : 1.0

        Behavior on color { ColorAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.animMs(180, 90)
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.springOvershoot
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 8
            spacing: 6

            Text {
                id: summaryLbl
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.summaryText
                color: root.selectedCount > 0 ? Theme.text : Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 12
                elide: Text.ElideRight
            }

            Rectangle {
                visible: root.selectedCount > 0
                implicitWidth: countLbl.implicitWidth + 10
                height: 18
                radius: 9
                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                border.width: 1
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)

                Text {
                    id: countLbl
                    anchors.centerIn: parent
                    text: String(root.selectedCount)
                    color: Theme.accent
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                }
            }

            SvgIcon {
                sourceName: "chevron-right"
                iconSize: 12
                color: Theme.textMuted
                rotation: 90
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusControl
            color: "transparent"
            border.width: 1.5
            border.color: Theme.accent
            opacity: (root.activeFocus && root.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: dropMouse
            anchors.fill: parent
            enabled: root.enabled && root.mode !== "chips"
            hoverEnabled: enabled
            cursorShape: Qt.ArrowCursor
            onClicked: root._openMenu()
        }
    }

    // Mode 2: Inline toggleable pill chips
    Flow {
        id: chipsFlow
        visible: root.mode === "chips"
        width: parent.width
        spacing: 6

        Repeater {
            model: root.mode === "chips" ? (root.options || []) : []
            delegate: Rectangle {
                id: chipItem
                required property var modelData
                readonly property var optVal: root._optValue(modelData)
                readonly property string optLbl: root._optLabel(modelData)
                readonly property string optIcon: (modelData !== null && typeof modelData === "object" && modelData.iconName) ? String(modelData.iconName) : ""
                readonly property bool isSel: {
                    const _cur = root._localValues;
                    return root._isSelected(optVal);
                }

                height: 28
                implicitWidth: chipRow.implicitWidth + 20
                radius: 14
                clip: true
                activeFocusOnTab: root.enabled && root.mode === "chips"
                color: isSel
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                    : (chipMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                border.width: isSel ? 1.5 : 1
                border.color: isSel
                    ? Theme.accent
                    : (chipMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle)
                scale: chipMouse.pressed ? 0.95 : 1.0

                Keys.onSpacePressed: (event) => {
                    if (root.enabled) {
                        root.toggleValue(optVal);
                        event.accepted = true;
                    }
                }
                Keys.onReturnPressed: (event) => {
                    if (root.enabled) {
                        root.toggleValue(optVal);
                        event.accepted = true;
                    }
                }
                Keys.onEnterPressed: (event) => {
                    if (root.enabled) {
                        root.toggleValue(optVal);
                        event.accepted = true;
                    }
                }

                Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.animMs(150, 90)
                        easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                        easing.overshoot: Theme.springOvershoot
                    }
                }

                RowLayout {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 5

                    SvgIcon {
                        visible: isSel || optIcon !== ""
                        sourceName: isSel ? "check" : optIcon
                        iconSize: 12
                        color: isSel ? Theme.accent : Theme.textSub
                    }

                    Text {
                        text: optLbl
                        color: isSel ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: isSel ? Font.DemiBold : Font.Normal
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: chipItem.radius
                    color: "transparent"
                    border.width: 1.5
                    border.color: Theme.accent
                    opacity: (chipItem.activeFocus && chipItem.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    id: chipMouse
                    anchors.fill: parent
                    enabled: root.enabled
                    hoverEnabled: root.enabled
                    cursorShape: Qt.ArrowCursor
                    onClicked: root.toggleValue(optVal)
                }
            }
        }
    }
}
