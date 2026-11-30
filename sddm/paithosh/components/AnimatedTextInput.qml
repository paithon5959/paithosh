import QtQuick
import ".."

TextInput {
    id: root

    property color textColor: SddmTheme.text
    property color cursorColor: SddmTheme.accent
    property int cursorSlideDuration: SddmTheme.reduceMotion ? 0 : 85
    property int charFadeDuration: SddmTheme.reduceMotion ? 0 : 180

    property string _lastText: ""

    color: (SddmTheme.reduceMotion || preeditText.length > 0) ? textColor : "transparent"
    selectedTextColor: SddmTheme.reduceMotion ? SddmTheme.accentFg : "transparent"
    selectionColor: Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.32)
    cursorDelegate: Item { width: 0; height: 0; visible: false }

    ListModel {
        id: charModel
    }

    Connections {
        target: SddmTheme
        function onReduceMotionChanged() {
            if (SddmTheme.reduceMotion) {
                charModel.clear();
                root._lastText = "";
            } else {
                root.syncCharModel(root.text, false);
            }
        }
    }

    function syncCharModel(newText, animate) {
        if (SddmTheme.reduceMotion) return;
        const oldText = _lastText;
        if (oldText === newText) return;

        const oldLen = oldText.length;
        const newLen = newText.length;
        const minLen = Math.min(oldLen, newLen);

        let prefix = 0;
        while (prefix < minLen && oldText.charCodeAt(prefix) === newText.charCodeAt(prefix))
            prefix++;

        let suffix = 0;
        while (suffix < (minLen - prefix) &&
               oldText.charCodeAt(oldLen - 1 - suffix) === newText.charCodeAt(newLen - 1 - suffix)) {
            suffix++;
        }

        const removeCount = oldLen - prefix - suffix;
        if (removeCount > 0)
            charModel.remove(prefix, removeCount);

        const insertCount = newLen - prefix - suffix;
        for (let i = 0; i < insertCount; i++) {
            const ch = (root.echoMode === TextInput.Password) ? "\u2022" : newText.charAt(prefix + i);
            charModel.insert(prefix + i, { "ch": ch, "isNew": animate });
        }

        _lastText = newText;
    }

    onTextChanged: syncCharModel(text, true)
    onEchoModeChanged: {
        _lastText = "";
        charModel.clear();
        syncCharModel(text, false);
    }

    Item {
        id: overlayClip
        anchors.fill: parent
        clip: true
        visible: !SddmTheme.reduceMotion && root.preeditText.length === 0

        Row {
            id: charRow
            y: Math.round((parent.height - height) / 2)
            x: {
                const cursorRectX = root.cursorRectangle.x;
                const overflow = cursorRectX - (overlayClip.width - 2);
                if (overflow > 0) return -overflow;
                return 0;
            }
            spacing: 0

            Repeater {
                model: charModel

                delegate: Item {
                    id: charSlot
                    required property string ch
                    required property bool isNew

                    width: charMetrics.advanceWidth
                    height: charText.implicitHeight
                    opacity: isNew ? 0.0 : 1.0
                    scale: isNew ? 0.85 : 1.0

                    Component.onCompleted: {
                        if (isNew) {
                            opacity = 1.0;
                            scale = 1.0;
                        }
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: root.charFadeDuration
                            easing.type: Easing.OutCubic
                        }
                    }
                    Behavior on scale {
                        NumberAnimation {
                            duration: root.charFadeDuration
                            easing.type: Easing.OutBack
                            easing.overshoot: 1.15
                        }
                    }

                    TextMetrics {
                        id: charMetrics
                        font: root.font
                        text: charSlot.ch
                    }

                    Text {
                        id: charText
                        text: charSlot.ch
                        font: root.font
                        color: root.textColor
                    }
                }
            }
        }
    }

    Rectangle {
        id: slidingCaret
        visible: root.activeFocus && !root.readOnly
        width: 2
        radius: 1
        height: Math.max(14, Math.round(root.font.pixelSize * 1.25))
        y: Math.round((root.height - height) / 2)
        x: Math.max(0, Math.min(root.width - width, Math.round(root.cursorRectangle.x)))
        color: root.cursorColor
        opacity: 1.0

        Behavior on x {
            enabled: root.cursorSlideDuration > 0
            NumberAnimation {
                duration: root.cursorSlideDuration
                easing.type: Easing.OutCubic
            }
        }

        SequentialAnimation on opacity {
            running: slidingCaret.visible && !SddmTheme.reduceMotion
            loops: Animation.Infinite
            onRunningChanged: {
                if (!running) slidingCaret.opacity = 1.0;
            }
            PauseAnimation { duration: 480 }
            NumberAnimation { to: 0.15; duration: 420; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 420; easing.type: Easing.InOutSine }
        }
    }
}
