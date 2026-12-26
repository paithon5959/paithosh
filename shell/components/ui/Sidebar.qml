import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import "../.."
import "../common"

Rectangle {
    id: root

    property bool compact: false
    property var navItems: [] // [{ key, label, iconName?, sub?, group?, hasChildren?, badge? }]
    property var footerNavItems: [] // [{ key, label, iconName?, badge? }] — pinned bottom nav items
    property string currentKey: ""
    property var openGroups: ({})
    property bool searchable: false
    property string searchPlaceholder: "Search"
    property string searchQuery: ""
    property string emptySearchText: "No matching items"
    property var isItemVisibleFn: null // optional function(item, searchQuery) -> bool
    property var isItemActiveFn: null  // optional function(item, currentKey) -> bool
    property int bottomLeftCorner: 0
    property int topLeftCorner: 0
    property bool customBodyEnabled: true
    readonly property bool _useCustomBody: customBodyEnabled && customBodySlot.children.length > 0

    property alias header: headerSlot.data
    property alias body: customBodySlot.data
    property alias footer: footerSlot.data
    property alias searchField: searchBox

    signal itemClicked(var item)
    signal groupToggled(string groupKey)
    signal searchEscapePressed()

    function isGroupOpen(groupKey) {
        if (!groupKey) return false;
        return Boolean(openGroups && openGroups[groupKey]);
    }

    function clearSearch() {
        searchBox.clear();
    }

    property int _kbdIndex: -1

    function _isNavVisible(it) {
        if (!it) return false;
        const qTrim = root.searchQuery.trim();
        if (root.isItemVisibleFn) return Boolean(root.isItemVisibleFn(it, root.searchQuery));
        if (qTrim !== "") return String(it.label || "").toLowerCase().indexOf(qTrim.toLowerCase()) >= 0;
        if (it.sub !== true) return true;
        return root.isGroupOpen(it.group || "");
    }

    function _isNavActive(it) {
        if (!it) return false;
        return root.isItemActiveFn ? Boolean(root.isItemActiveFn(it, root.currentKey)) : (root.currentKey === it.key);
    }

    function _visibleNavIndices() {
        const arr = root.navItems || [];
        const out = [];
        for (let i = 0; i < arr.length; ++i) {
            if (_isNavVisible(arr[i])) out.push(i);
        }
        return out;
    }

    function _syncKbdIndex() {
        const vis = _visibleNavIndices();
        if (vis.length === 0) {
            _kbdIndex = -1;
            return;
        }
        if (vis.indexOf(_kbdIndex) >= 0) return;
        const arr = root.navItems || [];
        for (let i = 0; i < vis.length; ++i) {
            if (_isNavActive(arr[vis[i]])) {
                _kbdIndex = vis[i];
                return;
            }
        }
        _kbdIndex = vis[0];
    }

    function _moveKbd(delta) {
        const vis = _visibleNavIndices();
        if (vis.length === 0) return;
        const curPos = vis.indexOf(_kbdIndex);
        const nextPos = curPos < 0 ? 0 : Math.max(0, Math.min(vis.length - 1, curPos + delta));
        _kbdIndex = vis[nextPos];
        navList.positionViewAtIndex(_kbdIndex, ListView.Contain);
    }

    function _activateKbd() {
        const arr = root.navItems || [];
        if (_kbdIndex < 0 || _kbdIndex >= arr.length) return;
        const it = arr[_kbdIndex];
        if (!it) return;
        if (it.hasChildren) root.groupToggled(it.group || "");
        root.itemClicked(it);
    }

    Layout.preferredWidth: compact ? Theme.sidebarCompactWidth : Theme.sidebarWidth
    Layout.fillHeight: true
    implicitWidth: compact ? Theme.sidebarCompactWidth : Theme.sidebarWidth
    color: Theme.pillBg
    bottomLeftRadius: bottomLeftCorner
    topLeftRadius: topLeftCorner
    activeFocusOnTab: root.enabled && !root._useCustomBody && navList.count > 0

    onActiveFocusChanged: {
        if (activeFocus && focusReason !== Qt.MouseFocusReason) _syncKbdIndex();
    }

    Keys.onUpPressed: (event) => {
        if (root.enabled && !root._useCustomBody) {
            _moveKbd(-1);
            event.accepted = true;
        }
    }
    Keys.onDownPressed: (event) => {
        if (root.enabled && !root._useCustomBody) {
            _moveKbd(1);
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: (event) => {
        if (root.enabled && !root._useCustomBody) {
            _syncKbdIndex();
            _activateKbd();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled && !root._useCustomBody) {
            _syncKbdIndex();
            _activateKbd();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled && !root._useCustomBody) {
            _syncKbdIndex();
            _activateKbd();
            event.accepted = true;
        }
    }

    Item {
        id: sidebarGradMask
        anchors.fill: parent
        visible: false
        layer.enabled: Theme.effectiveShellGradient && (root.topLeftCorner > 0 || root.bottomLeftCorner > 0) && root.visible

        Rectangle {
            anchors.fill: parent
            topLeftRadius: root.topLeftCorner
            bottomLeftRadius: root.bottomLeftCorner
            color: "#ffffff"
        }
    }

    ThemeGradientFill {
        anchors.fill: parent
        enabled: Theme.effectiveShellGradient
        color1: Theme.pillBg
        colorMid: Theme.pillBgMid
        color2: Theme.pillBg2
        cornerRadius: 0
        layer.enabled: Theme.effectiveShellGradient && (root.topLeftCorner > 0 || root.bottomLeftCorner > 0) && root.visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: sidebarGradMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 0.5
        }
    }

    // 1px right border divider
    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 1
        color: Theme.borderSubtle
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        ColumnLayout {
            id: headerSlot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: 8
        }

        InputField {
            id: searchBox
            visible: root.searchable
            Layout.fillWidth: true
            iconName: "search"
            placeholder: root.searchPlaceholder
            typeToSearch: true
            onLiveTextChanged: root.searchQuery = liveText
            onEscapePressed: root.searchEscapePressed()
        }

        Rectangle {
            visible: headerSlot.visible || root.searchable
            Layout.fillWidth: true
            height: 1
            color: Theme.borderSubtle
        }

        // Custom content slot when caller manages its own body list
        ColumnLayout {
            id: customBodySlot
            visible: root._useCustomBody
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
        }

        // Standard Settings-style Tree Navigation List
        ListView {
            id: navList
            visible: !root._useCustomBody
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 0
            boundsBehavior: Flickable.StopAtBounds
            model: root.navItems

            readonly property bool hasAnyMatch: {
                const q = root.searchQuery.trim().toLowerCase();
                if (q === "") return true;
                const arr = root.navItems || [];
                for (let i = 0; i < arr.length; ++i) {
                    const it = arr[i];
                    if (root.isItemVisibleFn) {
                        if (root.isItemVisibleFn(it, root.searchQuery)) return true;
                    } else if (String(it.label || "").toLowerCase().indexOf(q) >= 0) {
                        return true;
                    }
                }
                return false;
            }

            delegate: Item {
                id: navDelegate
                required property var modelData
                required property int index
                readonly property string qTrim: root.searchQuery.trim()
                readonly property bool isSub: modelData.sub === true
                readonly property bool isVisible: root._isNavVisible(modelData)
                readonly property bool isActive: root._isNavActive(modelData)
                readonly property bool hasKbdFocus: root.activeFocus && root.focusReason !== Qt.MouseFocusReason && index === root._kbdIndex

                width: navList.width
                height: isVisible ? (isSub ? 32 : 36) : 0
                visible: height > 0
                clip: true

                Behavior on height {
                    NumberAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: 1
                    anchors.bottomMargin: 1
                    radius: Theme.radiusControl
                    clip: true
                    color: navDelegate.isActive ? Theme.cardHover : (navMouse.containsMouse ? Theme.cardBg : "transparent")
                    border.width: navDelegate.hasKbdFocus ? 1.5 : 0
                    border.color: navDelegate.hasKbdFocus ? Theme.accent : "transparent"
                    scale: navMouse.pressed ? 0.96 : 1.0

                    Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }

                    // Active Accent Pill Indicator
                    Rectangle {
                        width: 3
                        height: navDelegate.isSub ? 16 : 18
                        radius: 2
                        anchors.left: parent.left
                        anchors.leftMargin: navDelegate.isSub ? 14 : 3
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        color: Theme.accent
                        opacity: navDelegate.isActive ? 1.0 : 0.0

                        Behavior on opacity { NumberAnimation { duration: Theme.animMs(160, 90); easing.type: Easing.OutCubic } }
                        Behavior on anchors.leftMargin { NumberAnimation { duration: Theme.animMs(140, 90); easing.type: Easing.OutCubic } }

                        ThemeGradientFill {
                            anchors.fill: parent
                            enabled: Theme.effectiveAccentGradient
                            color1: Theme.accent
                            colorMid: Theme.accentMid
                            color2: Theme.accent2
                            cornerRadius: 2
                        }
                    }

                    // Nested vertical guide line
                    Rectangle {
                        visible: navDelegate.isSub
                        width: 1
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.leftMargin: 15
                        color: Theme.borderSubtle
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: navDelegate.isSub ? 26 : 12
                        anchors.rightMargin: 8
                        spacing: 6

                        SvgIcon {
                            visible: (modelData.iconName || "") !== ""
                            sourceName: modelData.iconName || ""
                            iconSize: 14
                            color: navDelegate.isActive ? Theme.text : Theme.textSub
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.label || ""
                            font.family: Theme.fontSans
                            font.pixelSize: navDelegate.isSub ? 12 : 13
                            font.weight: navDelegate.isActive ? Font.DemiBold : Font.Normal
                            color: navDelegate.isActive ? Theme.text : Theme.textSub
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: (modelData.badge || "") !== ""
                            text: modelData.badge || ""
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textMuted
                        }

                        SvgIcon {
                            visible: modelData.hasChildren === true && navDelegate.qTrim === ""
                            sourceName: "chevron-right"
                            iconSize: 13
                            color: Theme.textMuted
                            rotation: root.isGroupOpen(modelData.group || "") ? 90 : 0
                            Behavior on rotation { NumberAnimation { duration: Theme.animMs(160, 90); easing.type: Easing.OutCubic } }
                        }
                    }

                    MouseArea {
                        id: navMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.ArrowCursor
                        onClicked: {
                            root._kbdIndex = navDelegate.index;
                            if (modelData.hasChildren) root.groupToggled(modelData.group || "");
                            root.itemClicked(modelData);
                        }
                    }
                }
            }

            Text {
                anchors.top: parent.top
                anchors.topMargin: 18
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                horizontalAlignment: Text.AlignHCenter
                text: root.emptySearchText
                font.family: Theme.fontSans
                font.pixelSize: 12
                color: Theme.textMuted
                elide: Text.ElideRight
                opacity: (!navList.hasAnyMatch && root.searchQuery.trim() !== "") ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Theme.animMs(160, 90); easing.type: Easing.OutCubic } }
            }
        }

        Rectangle {
            visible: Array.isArray(root.footerNavItems) && root.footerNavItems.length > 0 && !root._useCustomBody
            Layout.fillWidth: true
            height: 1
            color: Theme.borderSubtle
        }

        ColumnLayout {
            id: footerNavList
            visible: Array.isArray(root.footerNavItems) && root.footerNavItems.length > 0 && !root._useCustomBody
            Layout.fillWidth: true
            spacing: 0

            Repeater {
                model: root.footerNavItems || []
                delegate: Item {
                    id: footerNavDelegate
                    required property var modelData
                    readonly property bool isActive: root.isItemActiveFn
                        ? Boolean(root.isItemActiveFn(modelData, root.currentKey))
                        : (root.currentKey === modelData.key)

                    Layout.fillWidth: true
                    implicitHeight: 36
                    height: 36
                    clip: true

                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 1
                        anchors.bottomMargin: 1
                        radius: Theme.radiusControl
                        clip: true
                        color: footerNavDelegate.isActive ? Theme.cardHover : (footerNavMouse.containsMouse ? Theme.cardBg : "transparent")
                        scale: footerNavMouse.pressed ? 0.96 : 1.0

                        Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }

                        Rectangle {
                            width: 3
                            height: 18
                            radius: 2
                            anchors.left: parent.left
                            anchors.leftMargin: 3
                            anchors.verticalCenter: parent.verticalCenter
                            clip: true
                            color: Theme.accent
                            opacity: footerNavDelegate.isActive ? 1.0 : 0.0

                            Behavior on opacity { NumberAnimation { duration: Theme.animMs(160, 90); easing.type: Easing.OutCubic } }

                            ThemeGradientFill {
                                anchors.fill: parent
                                enabled: Theme.effectiveAccentGradient
                                color1: Theme.accent
                                colorMid: Theme.accentMid
                                color2: Theme.accent2
                                cornerRadius: 2
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 6

                            SvgIcon {
                                visible: (modelData.iconName || "") !== ""
                                sourceName: modelData.iconName || ""
                                iconSize: 14
                                color: footerNavDelegate.isActive ? Theme.text : Theme.textSub
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: modelData.label || ""
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: footerNavDelegate.isActive ? Font.DemiBold : Font.Normal
                                color: footerNavDelegate.isActive ? Theme.text : Theme.textSub
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: (modelData.badge || "") !== ""
                                text: modelData.badge || ""
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.textMuted
                            }
                        }

                        MouseArea {
                            id: footerNavMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: root.itemClicked(modelData)
                        }
                    }
                }
            }
        }

        ColumnLayout {
            id: footerSlot
            visible: children.length > 0
            Layout.fillWidth: true
            spacing: 6
        }
    }
}
