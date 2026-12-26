import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    property var options: [] // Array of string or { value, label, iconName, enabled }
    property var currentValue: ""
    property string currentText: ""
    property string placeholder: "Select..."
    property var menuRef: null
    property var menuHost: null
    property int maxMenuHeight: 260
    property int minMenuWidth: 196

    signal selected(var value, string label)

    property var _ownedMenu: null

    function _optionValue(opt) {
        if (opt !== null && typeof opt === "object") {
            return opt.value !== undefined ? opt.value : (opt.label !== undefined ? opt.label : "");
        }
        return opt;
    }

    function _optionLabel(opt) {
        if (opt !== null && typeof opt === "object") {
            return String(opt.label !== undefined ? opt.label : (opt.text !== undefined ? opt.text : _optionValue(opt)));
        }
        return String(opt === undefined || opt === null ? "" : opt);
    }

    readonly property string resolvedLabel: {
        if (currentText !== "") return currentText;
        const arr = options || [];
        for (let i = 0; i < arr.length; ++i) {
            if (_optionValue(arr[i]) === currentValue) {
                return _optionLabel(arr[i]);
            }
        }
        if (currentValue !== undefined && currentValue !== null && String(currentValue) !== "") {
            return String(currentValue);
        }
        return placeholder;
    }

    readonly property bool _showingPlaceholder: {
        if (currentText !== "") return false;
        const arr = options || [];
        for (let i = 0; i < arr.length; ++i) {
            if (_optionValue(arr[i]) === currentValue) return false;
        }
        return currentValue === undefined || currentValue === null || String(currentValue) === "";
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

    Component.onDestruction: {
        if (_ownedMenu) {
            _ownedMenu.destroy();
            _ownedMenu = null;
        }
    }

    function _openMenu() {
        const menu = root._ensureMenu();
        if (!menu) return;
        const host = menu.parent || root._resolveHost();
        const mw = Math.max(root.minMenuWidth, root.width);
        const pt = root.mapToItem(host, root.width - mw, root.height + 4);
        const arr = root.options || [];
        const opts = [];
        for (let i = 0; i < arr.length; ++i) {
            const raw = arr[i];
            const val = root._optionValue(raw);
            const lbl = root._optionLabel(raw);
            const icon = (raw !== null && typeof raw === "object" && raw.iconName) ? String(raw.iconName) : "";
            const en = (raw !== null && typeof raw === "object" && raw.enabled !== undefined) ? Boolean(raw.enabled) : true;
            const hasVal = root.currentValue !== "" && root.currentValue !== undefined && root.currentValue !== null;
            const isChecked = hasVal ? (val === root.currentValue) : (root.currentText !== "" && lbl === root.currentText);
            opts.push({
                text: lbl,
                iconName: icon,
                enabled: en,
                checked: isChecked,
                action: function() {
                    root.selected(val, lbl);
                }
            });
        }
        menu.menuWidth = mw;
        menu.openAt(pt.x, pt.y, opts, {
            anchorHeight: root.height,
            gap: 4,
            maxHeight: root.maxMenuHeight,
            alignRight: true
        });
    }

    height: Theme.controlHeight
    implicitHeight: Theme.controlHeight
    implicitWidth: Math.max(126, selLbl.implicitWidth + 32)
    radius: Theme.radiusControl
    clip: true
    activeFocusOnTab: root.enabled
    opacity: enabled ? 1.0 : 0.38
    color: (root.enabled && selMouse.containsMouse)
        ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08))
        : Theme.surfaceRaised
    border.width: 1
    border.color: (root.enabled && selMouse.containsMouse)
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
        : Theme.borderSubtle
    scale: (root.enabled && selMouse.pressed) ? 0.96 : 1.0

    Keys.onSpacePressed: (event) => {
        if (root.enabled) {
            root._openMenu();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled) {
            root._openMenu();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled) {
            root._openMenu();
            event.accepted = true;
        }
    }

    Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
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
            id: selLbl
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.resolvedLabel
            color: root._showingPlaceholder ? Theme.textMuted : Theme.text
            font.family: Theme.fontSans
            font.pixelSize: 12
            elide: Text.ElideRight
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
        radius: root.radius
        color: "transparent"
        border.width: 1.5
        border.color: Theme.accent
        opacity: (root.activeFocus && root.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: selMouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: Qt.ArrowCursor
        onClicked: root._openMenu()
    }
}
