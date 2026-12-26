import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "tabs"

Item {
    id: root

    required property var shellState

    readonly property string activeTab: shellState.dashboardTab
    readonly property var tabKeys: ["mission", "tasks", "power"]
    readonly property int targetWidth: (activeTab === "tasks" || (activeTab === "mission" && NotificationService.unreadCount > 0)) ? 720 : 408

    function cycleTab(delta) {
        const idx = tabKeys.indexOf(activeTab);
        const next = (Math.max(0, idx) + delta + tabKeys.length) % tabKeys.length;
        shellState.dashboardTab = tabKeys[next];
    }

    focus: true
    Keys.onEscapePressed: root.shellState.closePopovers()
    Keys.onLeftPressed: if (tabBar.activeFocus || root.activeFocus) cycleTab(-1)
    Keys.onRightPressed: if (tabBar.activeFocus || root.activeFocus) cycleTab(1)
    Keys.onPressed: function(event) {
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
            cycleTab(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
            event.accepted = true;
        }
    }

    implicitWidth: targetWidth
    implicitHeight: tabBar.height + 12 + activeContentHeight

    readonly property real activeContentHeight: {
        if (activeTab === "tasks") return tasksTab.item ? tasksTab.item.implicitHeight : 360;
        if (activeTab === "power") return powerTab.item ? powerTab.item.implicitHeight : 280;
        return missionTab.item ? missionTab.item.implicitHeight : 360;
    }

    onVisibleChanged: {
        TelemetryService.setMonitorActive(visible && activeTab === "tasks");
    }
    onActiveTabChanged: {
        TelemetryService.setMonitorActive(visible && activeTab === "tasks");
        if (activeTab === "tasks" && tasksTab.item) tasksTab.item.animateSparklines();
    }

    // 3-Column Equal Tab Bar
    Rectangle {
        id: tabBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 36
        radius: 14
        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true

        GridLayout {
            anchors.fill: parent
            anchors.margins: 4
            columns: 3
            columnSpacing: 4

            Repeater {
                model: [
                    { key: "mission", label: "Mission Control" },
                    { key: "tasks", label: "Task Manager" },
                    { key: "power", label: "Power Station" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isSelected: root.activeTab === modelData.key

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 0
                    radius: 10
                    clip: true
                    color: isSelected ? Theme.accent : (tabMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08) : "transparent")
                    scale: tabMouse.pressed ? Theme.pressScaleBtn : 1.0

                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: modelData.label
                        color: isSelected ? Theme.accentFg : (tabMouse.containsMouse ? Theme.text : Theme.textSub)
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight

                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.ArrowCursor
                        onClicked: root.shellState.dashboardTab = modelData.key
                    }
                }
            }
        }
    }

    // Tab Panels Container
    Item {
        id: panelsArea
        anchors.top: tabBar.bottom
        anchors.topMargin: 12
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true

        component DashTabSlot: Loader {
            required property string tabKey
            required property string qmlSource
            property bool passShellState: false
            width: parent.width
            opacity: root.activeTab === tabKey ? 1.0 : 0.0
            y: Theme.reduceMotion ? 0 : (root.activeTab === tabKey ? 0 : 8)
            visible: opacity > 0.01
            active: root.activeTab === tabKey || opacity > 0.01
            function ensureSource() {
                if (active && source.toString() === "") {
                    setSource(qmlSource, passShellState ? { shellState: root.shellState } : {});
                }
            }
            Component.onCompleted: ensureSource()
            onActiveChanged: ensureSource()
            Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }
        }

        DashTabSlot { id: missionTab; tabKey: "mission"; qmlSource: "tabs/MissionControlTab.qml"; passShellState: true }
        DashTabSlot {
            id: tasksTab; tabKey: "tasks"; qmlSource: "tabs/TaskManagerTab.qml"
            onLoaded: if (root.activeTab === "tasks" && item) item.animateSparklines()
        }
        DashTabSlot { id: powerTab; tabKey: "power"; qmlSource: "tabs/PowerStationTab.qml" }
    }
}
