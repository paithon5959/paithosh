import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."
import "../services"
import "common"

PanelWindow {
    id: root

    required property var shellState

    readonly property bool isBottom: shellState.barPosition === "bottom"
    readonly property bool popoverActive: shellState.openPopover !== ""
    readonly property bool toastActive: !popoverActive && NotificationService.activeToast !== null
    readonly property bool showCard: popoverActive || toastActive
    readonly property string activeMode: popoverActive ? shellState.openPopover : (toastActive ? "toast" : "")
    property string displayMode: ""
    onActiveModeChanged: {
        if (activeMode !== "") displayMode = activeMode;
    }
    readonly property bool barHidden: shellState.activeIslandHidden

    screen: shellState.activeScreen || shellState.primaryScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    visible: showCard || cardBox.opacity > 0.01

    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "paithosh-popover"
    WlrLayershell.keyboardFocus: {
        if (!popoverActive || shellState.openPopover === "search") return WlrKeyboardFocus.None;
        if (shellState.openPopover === "overview") return WlrKeyboardFocus.Exclusive;
        return WlrKeyboardFocus.OnDemand;
    }

    Item {
        id: emptyMask
        width: 0
        height: 0
    }

    Item {
        id: fullScreenMask
        anchors.fill: parent
        anchors.topMargin: root.isBottom ? 0 : (Theme.topOffsetHover + Theme.islandHeight)
        anchors.bottomMargin: root.isBottom ? (Theme.topOffsetHover + Theme.islandHeight) : 0
    }

    mask: Region {
        item: root.popoverActive ? fullScreenMask : (root.toastActive ? cardBox : emptyMask)
    }

    Connections {
        target: root.shellState
        function onOpenPopoverChanged() {
            const p = root.shellState.openPopover;
            if (p === "launcher") {
                Qt.callLater(function() { if (launcherLoader.item) launcherLoader.item.resetAndFocus(); });
            } else if (p === "clipboard") {
                Qt.callLater(function() { if (clipboardLoader.item) clipboardLoader.item.resetAndFocus(); });
            } else if (p === "cheatsheet") {
                Qt.callLater(function() { if (cheatsheetLoader.item) cheatsheetLoader.item.resetAndFocus(); });
            } else if (p === "overview") {
                Qt.callLater(function() { if (overviewLoader.item) overviewLoader.item.resetAndFocus(); });
            }
            if (p !== "" && p !== "search" && p !== "overview") {
                rootFocusItem.forceActiveFocus();
            }
        }
    }

    Item {
        id: rootFocusItem
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.shellState.closePopovers()
    }

    // Smooth dim backdrop when Workspace Overview is active
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: root.activeMode === "overview" ? 0.42 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: Theme.reduceMotion ? 100 : 220; easing.type: Easing.OutCubic }
        }
    }

    // Outside click catcher (only active when popover is open)
    MouseArea {
        anchors.fill: parent
        enabled: root.popoverActive
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.shellState.closePopovers()
    }

    Rectangle {
        id: cardBox
        anchors.horizontalCenter: parent.horizontalCenter
        property real baseMargin: (root.displayMode === "toast" && root.barHidden)
            ? Theme.topOffsetHover
            : (root.shellState.activeIslandEdgeOffset + Theme.islandHeight + 10)
        Behavior on baseMargin {
            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
        }
        property real slideOffset: root.showCard ? 0 : (root.isBottom ? 14 : -14)
        Behavior on slideOffset {
            NumberAnimation {
                duration: Theme.reduceMotion ? 100 : (root.showCard ? Theme.springMs : 200)
                easing.type: Theme.reduceMotion ? Easing.OutCubic : (root.showCard ? Easing.OutBack : Easing.OutCubic)
                easing.overshoot: Theme.reduceMotion ? 0.0 : 1.15
            }
        }
        y: (root.isBottom ? (root.height - height - baseMargin) : baseMargin) + slideOffset
        width: {
            let w = 420;
            if (root.displayMode === "launcher") w = (launcherLoader.item ? launcherLoader.item.implicitWidth : 520) + 32;
            else if (root.displayMode === "clipboard") w = (clipboardLoader.item ? clipboardLoader.item.implicitWidth : 440) + 32;
            else if (root.displayMode === "dashboard") w = (dashboardLoader.item ? dashboardLoader.item.implicitWidth : 420) + 32;
            else if (root.displayMode === "search") w = (searchResultsLoader.item ? searchResultsLoader.item.implicitWidth : 520) + 32;
            else if (root.displayMode === "cheatsheet") w = (cheatsheetLoader.item ? cheatsheetLoader.item.implicitWidth : 560) + 32;
            else if (root.displayMode === "overview") w = (overviewLoader.item ? overviewLoader.item.implicitWidth : 760) + 32;
            else if (root.displayMode === "toast") w = (toastLoader.item ? toastLoader.item.implicitWidth : 300) + 40;
            return root.width > 32 ? Math.min(w, root.width - 32) : w;
        }
        height: {
            let h = 200;
            if (root.displayMode === "launcher") h = (launcherLoader.item ? launcherLoader.item.implicitHeight : 420) + 32;
            else if (root.displayMode === "clipboard") h = (clipboardLoader.item ? clipboardLoader.item.implicitHeight : 420) + 32;
            else if (root.displayMode === "dashboard") h = (dashboardLoader.item ? dashboardLoader.item.implicitHeight : 460) + 32;
            else if (root.displayMode === "search") h = (searchResultsLoader.item ? searchResultsLoader.item.implicitHeight : 360) + 32;
            else if (root.displayMode === "cheatsheet") h = (cheatsheetLoader.item ? cheatsheetLoader.item.implicitHeight : 380) + 32;
            else if (root.displayMode === "overview") h = (overviewLoader.item ? overviewLoader.item.implicitHeight : 420) + 32;
            else if (root.displayMode === "toast") h = (toastLoader.item ? toastLoader.item.implicitHeight : 52) + 32;
            const maxH = root.height - baseMargin - 24;
            return maxH > 0 ? Math.min(h, maxH) : h;
        }
        radius: root.displayMode === "toast" ? 22 : 26
        color: Theme.pillBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true
        opacity: root.showCard ? 1.0 : 0.0
        visible: opacity > 0.01
        onVisibleChanged: {
            if (!visible && !root.showCard) root.displayMode = "";
        }
        scale: Theme.reduceMotion ? 1.0 : (root.showCard ? 1.0 : 0.94)
        transformOrigin: root.isBottom ? Item.Bottom : Item.Top

        onOpacityChanged: {
            if (opacity <= 0.01 && !root.showCard) {
                root.displayMode = "";
            }
        }

        Behavior on width {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            enabled: !Theme.reduceMotion
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: Theme.reduceMotion ? 100 : (root.showCard ? 220 : 180); easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: !Theme.reduceMotion
            NumberAnimation {
                duration: root.showCard ? Theme.springMs : 200
                easing.type: root.showCard ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: 1.15
            }
        }

        // Prevent clicks inside card from propagating to outside-click MouseArea
        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: Theme.shellGradientEnabled
            color1: Theme.pillBg
            colorMid: Theme.pillBgMid
            color2: Theme.pillBg2
            cornerRadius: Math.max(0, cardBox.radius - 1)
        }

        MouseArea {
            anchors.fill: parent
            onClicked: function(mouse) { mouse.accepted = true; }
        }

        component PopoverSlot: Loader {
            required property string mode
            required property string qmlSource
            property bool focusOnLoad: false
            property bool keepWarm: false
            property bool _everActive: false
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.margins: 16
            active: (keepWarm && _everActive) || root.activeMode === mode || (root.displayMode === mode && cardBox.opacity > 0.01)
            visible: root.displayMode === mode
            Connections {
                target: root
                function onActiveModeChanged() {
                    if (keepWarm && root.activeMode === mode) _everActive = true;
                }
            }
            function ensureSource() {
                if (active && source.toString() === "") setSource(qmlSource, { shellState: root.shellState });
            }
            Component.onCompleted: {
                if (keepWarm && root.activeMode === mode) _everActive = true;
                ensureSource();
            }
            onActiveChanged: ensureSource()
            onLoaded: {
                if (focusOnLoad && root.activeMode === mode && item) item.resetAndFocus();
            }
        }

        PopoverSlot { id: launcherLoader; mode: "launcher"; qmlSource: "LauncherView.qml"; focusOnLoad: true; keepWarm: true }
        PopoverSlot { id: clipboardLoader; mode: "clipboard"; qmlSource: "ClipboardView.qml"; focusOnLoad: true }
        PopoverSlot { id: dashboardLoader; mode: "dashboard"; qmlSource: "DashboardView.qml" }
        PopoverSlot { id: searchResultsLoader; mode: "search"; qmlSource: "SearchResultsView.qml"; keepWarm: true }
        PopoverSlot { id: cheatsheetLoader; mode: "cheatsheet"; qmlSource: "CommandCheatsheetView.qml"; focusOnLoad: true; keepWarm: true }
        PopoverSlot { id: overviewLoader; mode: "overview"; qmlSource: "WorkspaceOverview.qml"; focusOnLoad: true; keepWarm: true }

        Connections {
            target: root.shellState
            function onGcRequested() {
                launcherLoader._everActive = false;
                searchResultsLoader._everActive = false;
                cheatsheetLoader._everActive = false;
                overviewLoader._everActive = false;
            }
        }

        Loader {
            id: toastLoader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.topMargin: 16
            active: root.activeMode === "toast" || (root.displayMode === "toast" && cardBox.opacity > 0.01)
            visible: root.displayMode === "toast"
            source: active ? "NotificationToast.qml" : ""
        }
    }
}
