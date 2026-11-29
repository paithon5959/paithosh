import QtQuick
import QtQuick.Layouts
import "."

Rectangle {
    id: root

    property string mode: "fallback" // "fallback" | "preview" | "notice"
    property string incidentKind: ""
    property string titleText: "Entered Blackspace"
    property string summaryText: ""
    property string failedRef: ""
    property string rollbackRef: ""
    property string compositorName: ""
    property string timestampText: ""
    property string logText: ""
    property bool copiedFeedback: false

    signal openTerminalRequested()
    signal openBrowserRequested()
    signal copyLogRequested()
    signal retryShellRequested()
    signal closeRequested()

    readonly property bool isPreview: mode === "preview"
    readonly property bool isFallback: mode === "fallback"

    readonly property string metadataLine: {
        const parts = [];
        if (incidentKind !== "") parts.push(incidentKind);
        if (failedRef !== "" && rollbackRef !== "") parts.push(failedRef + " → " + rollbackRef);
        else if (failedRef !== "") parts.push(failedRef);
        if (compositorName !== "") parts.push(compositorName);
        if (timestampText !== "") parts.push(timestampText);
        return parts.join(" • ");
    }

    color: BlackspaceTheme.surfaceBg
    radius: 20
    border.width: 1
    border.color: BlackspaceTheme.borderSubtle
    clip: true

    onCopyLogRequested: {
        copiedFeedback = true;
        copyResetTimer.restart();
    }

    Timer {
        id: copyResetTimer
        interval: 1800
        repeat: false
        onTriggered: root.copiedFeedback = false
    }

    component ActionPill: Item {
        id: pillRoot
        property string text: ""
        property string iconName: ""
        property bool primary: false
        property bool danger: false
        signal triggered()

        implicitWidth: pillRow.implicitWidth + 24
        implicitHeight: 34
        height: 34
        scale: pillMouse.pressed ? 0.94 : 1.0

        Behavior on scale {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutBack
                easing.overshoot: BlackspaceTheme.springOvershoot
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 10
            clip: true
            color: {
                if (pillRoot.primary) return pillMouse.containsMouse ? Qt.rgba(BlackspaceTheme.accent.r, BlackspaceTheme.accent.g, BlackspaceTheme.accent.b, 0.88) : BlackspaceTheme.accent;
                if (pillRoot.danger) return pillMouse.containsMouse ? Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.22) : Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.12);
                return pillMouse.containsMouse ? BlackspaceTheme.cardHover : BlackspaceTheme.cardBg;
            }
            border.width: pillRoot.primary ? 0 : 1
            border.color: pillRoot.danger
                ? Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.40)
                : (pillMouse.containsMouse ? Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.28) : BlackspaceTheme.borderSubtle)

            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

            RowLayout {
                id: pillRow
                anchors.centerIn: parent
                width: Math.min(implicitWidth, Math.max(0, parent.width - 16))
                spacing: 6

                BlackspaceIcon {
                    visible: pillRoot.iconName !== ""
                    sourceName: pillRoot.iconName
                    iconSize: 13
                    color: btnLabel.color
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    id: btnLabel
                    text: pillRoot.text
                    font.family: BlackspaceTheme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: {
                        if (pillRoot.primary) return BlackspaceTheme.accentFg;
                        if (pillRoot.danger) return BlackspaceTheme.dangerText;
                        return BlackspaceTheme.text;
                    }
                    elide: Text.ElideRight
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }

        MouseArea {
            id: pillMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pillRoot.triggered()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                width: 36
                height: 36
                radius: 10
                color: root.isPreview
                    ? BlackspaceTheme.surfaceRaised
                    : Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.14)
                border.width: 1
                border.color: root.isPreview
                    ? BlackspaceTheme.borderSubtle
                    : Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.38)

                BlackspaceIcon {
                    anchors.centerIn: parent
                    sourceName: root.isPreview ? "eye" : "alert-triangle"
                    iconSize: 18
                    color: root.isPreview ? BlackspaceTheme.text : BlackspaceTheme.danger
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2

                Text {
                    text: root.titleText
                    font.family: BlackspaceTheme.fontSans
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: BlackspaceTheme.text
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }

                Text {
                    visible: root.metadataLine !== ""
                    text: root.metadataLine
                    font.family: BlackspaceTheme.fontMono
                    font.pixelSize: 11
                    color: BlackspaceTheme.textMuted
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }
            }

            Item {
                width: 30
                height: 30
                scale: closeMouse.pressed ? 0.92 : 1.0
                Behavior on scale {
                    NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: BlackspaceTheme.springOvershoot }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: closeMouse.containsMouse ? BlackspaceTheme.cardHover : BlackspaceTheme.surfaceRaised
                    border.width: 1
                    border.color: BlackspaceTheme.borderSubtle
                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    BlackspaceIcon {
                        anchors.centerIn: parent
                        sourceName: "close"
                        iconSize: 13
                        color: BlackspaceTheme.textSub
                    }
                }

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closeRequested()
                }
            }
        }

        // Semantic Status / Info Banner
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: bannerText.implicitHeight + 20
            radius: 12
            clip: true
            color: root.isPreview
                ? BlackspaceTheme.surfaceRaised
                : Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.10)
            border.width: 1
            border.color: root.isPreview
                ? BlackspaceTheme.borderSubtle
                : Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.35)

            Text {
                id: bannerText
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 12
                }
                text: root.isPreview
                    ? "Blackspace recovery preview. Press your close-window binding (Super + Q) at any time to return to Paithosh."
                    : (root.summaryText !== "" ? root.summaryText : "Session recovery active. Inspect the log below or launch a terminal and browser to fix the configuration.")
                font.family: BlackspaceTheme.fontSans
                font.pixelSize: 12
                color: root.isPreview ? BlackspaceTheme.textSub : BlackspaceTheme.dangerText
                wrapMode: Text.WordWrap
            }
        }

        // Scrollable Monospace Diagnostic Log
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 12
            color: BlackspaceTheme.pillBg
            border.width: 1
            border.color: BlackspaceTheme.borderSubtle
            clip: true

            Flickable {
                id: logFlick
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: logEdit.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                TextEdit {
                    id: logEdit
                    width: logFlick.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    font.family: BlackspaceTheme.fontMono
                    font.pixelSize: 11
                    color: BlackspaceTheme.textSub
                    selectionColor: Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.22)
                    selectedTextColor: BlackspaceTheme.text
                    text: root.logText !== "" ? root.logText : (root.isPreview ? "No active incident — running interactive Blackspace preview." : "No diagnostic log output captured.")
                }
            }

            Rectangle {
                anchors {
                    right: parent.right
                    rightMargin: 5
                    top: parent.top
                    topMargin: 8 + Math.max(0, Math.min(1, logFlick.visibleArea.yPosition)) * Math.max(0, parent.height - 16)
                }
                width: 4
                height: Math.max(24, Math.min(parent.height - 16, logFlick.visibleArea.heightRatio * (parent.height - 16)))
                radius: 2
                color: Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.22)
                visible: logFlick.contentHeight > logFlick.height
            }
        }

        // Bottom Action Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ActionPill {
                iconName: "terminal"
                text: "Terminal"
                onTriggered: root.openTerminalRequested()
            }

            ActionPill {
                iconName: "globe"
                text: "Browser"
                onTriggered: root.openBrowserRequested()
            }

            ActionPill {
                iconName: "copy"
                text: root.copiedFeedback ? "Copied" : "Copy Log"
                onTriggered: root.copyLogRequested()
            }

            Item { Layout.fillWidth: true }

            ActionPill {
                visible: root.isFallback
                iconName: "refresh"
                text: "Retry Shell"
                primary: true
                onTriggered: root.retryShellRequested()
            }

            ActionPill {
                iconName: "close"
                text: root.isFallback ? "Hide" : "Close"
                onTriggered: root.closeRequested()
            }
        }
    }
}
