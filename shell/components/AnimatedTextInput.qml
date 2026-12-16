import QtQuick
import ".."
import "../services"

TextInput {
    id: root

    property color textColor: Theme.text
    property color cursorColor: Theme.accent
    property int cursorSlideDuration: Theme.reduceMotion ? 0 : 85
    property int charFadeDuration: Theme.reduceMotion ? 0 : 180
    property bool soundEnabled: true
    property bool typeToSearch: false

    function handleTypeToSearch(event) {
        if (!typeToSearch || !event || event.accepted || activeFocus || !visible || !enabled || readOnly)
            return false;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        const ch = event.text;
        if (!ch || ch.length === 0)
            return false;
        const code = ch.charCodeAt(0);
        if (code <= 32 || code === 127)
            return false;
        forceActiveFocus();
        if (selectedText.length > 0)
            remove(selectionStart, selectionEnd);
        _playKeySound();
        insert(cursorPosition, ch);
        event.accepted = true;
        return true;
    }

    readonly property string composedText: preeditText.length > 0
        ? (text.slice(0, cursorPosition) + preeditText + text.slice(cursorPosition))
        : text

    property string _liveText: ""
    readonly property string liveText: _liveText
    property bool _liveTextSyncQueued: false
    property bool _hadPreedit: false

    function _syncLiveText() {
        _liveTextSyncQueued = false;
        const next = composedText;
        _hadPreedit = preeditText.length > 0;
        if (_liveText !== next) {
            _liveText = next;
        }
    }

    function _scheduleLiveTextSync() {
        if (preeditText.length > 0 || _hadPreedit) {
            if (!_liveTextSyncQueued) {
                _liveTextSyncQueued = true;
                Qt.callLater(_syncLiveText);
            }
        } else {
            _syncLiveText();
        }
    }

    function clearWithIme() {
        if (preeditText.length > 0 && typeof Qt !== "undefined" && Qt.inputMethod) {
            Qt.inputMethod.reset();
        }
        text = "";
        _hadPreedit = false;
        _liveTextSyncQueued = false;
        if (_liveText !== "") {
            _liveText = "";
        }
    }

    property string _lastText: ""
    property string _lastSoundText: ""
    property string _lastPreeditText: ""
    property bool _emptyBackspacePopped: false
    property double _lastKeySoundMs: 0

    function _playKeySound() {
        if (!root.soundEnabled) return;
        const now = Date.now();
        if (now - root._lastKeySoundMs < 24) return;
        root._lastKeySoundMs = now;
        SoundService.playKey();
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Backspace && root.text.length === 0 && root.preeditText.length === 0) {
            if (!root._emptyBackspacePopped) {
                root._emptyBackspacePopped = true;
                if (root.soundEnabled) SoundService.playBubblePop();
            }
            return;
        }
        root._emptyBackspacePopped = false;
        if (event.key !== Qt.Key_Shift && event.key !== Qt.Key_Control &&
            event.key !== Qt.Key_Alt && event.key !== Qt.Key_Meta) {
            root._playKeySound();
        }
    }

    Keys.onReleased: function(event) {
        if (event.key === Qt.Key_Backspace && !event.isAutoRepeat) {
            root._emptyBackspacePopped = false;
        }
    }

    color: (Theme.reduceMotion || preeditText.length > 0) ? textColor : "transparent"
    selectedTextColor: Theme.reduceMotion ? Theme.accentFg : "transparent"
    selectionColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32)
    verticalAlignment: TextInput.AlignVCenter
    cursorDelegate: Item { width: 0; height: 0; visible: false }

    ListModel {
        id: charModel
    }

    Connections {
        target: Theme
        function onReduceMotionChanged() {
            if (Theme.reduceMotion) {
                charModel.clear();
                root._lastText = "";
            } else {
                root.syncCharModel(root.text, false);
            }
        }
    }

    function syncCharModel(newText, animate) {
        if (Theme.reduceMotion) return;
        const oldText = _lastText;
        if (oldText === newText)
            return;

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
            charModel.insert(prefix + i, {
                ch: newText.charAt(prefix + i),
                fade: animate
            });
        }

        _lastText = newText;
    }

    Component.onCompleted: {
        _lastSoundText = text;
        _lastPreeditText = preeditText;
        _hadPreedit = preeditText.length > 0;
        _liveText = composedText;
        if (text.length > 0)
            syncCharModel(text, false);
    }

    onPreeditTextChanged: {
        const next = preeditText;
        if (next !== _lastPreeditText) {
            _lastPreeditText = next;
            if (activeFocus && !readOnly) {
                _playKeySound();
            }
            smoothCursor.restartBlink();
        }
        _scheduleLiveTextSync();
    }

    onTextChanged: {
        const prevText = _lastSoundText;
        _lastSoundText = text;
        syncCharModel(text, activeFocus);
        if (activeFocus && !readOnly && text !== prevText) {
            const isProgrammaticClear = (text.length === 0 && prevText.length > 1);
            if (!isProgrammaticClear) {
                _playKeySound();
            }
        }
        smoothCursor.restartBlink();
        _scheduleLiveTextSync();
    }
    onCursorPositionChanged: {
        smoothCursor.restartBlink();
        if (preeditText.length > 0) _scheduleLiveTextSync();
    }

    Repeater {
        id: charRepeater
        model: Theme.reduceMotion ? 0 : charModel
        visible: !Theme.reduceMotion && root.preeditText.length === 0

        delegate: Text {
            id: charText
            readonly property rect charRect: {
                const _t = root.text;
                const _c = root.cursorPosition;
                const _w = root.width;
                const _h = root.height;
                const _i = index;
                return root.positionToRectangle(_i);
            }
            x: charRect.x
            y: charRect.y
            height: charRect.height
            verticalAlignment: Text.AlignVCenter
            font: root.font
            color: root.textColor
            text: root.echoMode === TextInput.Password ? "●" : model.ch
            opacity: 1.0

            Component.onCompleted: {
                if (model.fade) {
                    opacity = 0.0;
                    fadeAnim.start();
                }
            }

            NumberAnimation {
                id: fadeAnim
                target: charText
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: root.charFadeDuration
                easing.type: Easing.OutCubic
            }
        }
    }

    Rectangle {
        id: smoothCursor
        x: root.cursorRectangle.x
        y: root.cursorRectangle.y + 2
        width: 2
        height: Math.max(12, root.cursorRectangle.height - 4)
        radius: 1
        color: root.cursorColor
        visible: root.activeFocus && !root.readOnly
        opacity: 1.0

        function restartBlink() {
            if (visible) blinkAnim.restart();
        }

        Behavior on x {
            NumberAnimation {
                duration: root.cursorSlideDuration
                easing.type: Easing.OutCubic
            }
        }
        Behavior on y {
            NumberAnimation {
                duration: root.cursorSlideDuration
                easing.type: Easing.OutCubic
            }
        }

        SequentialAnimation {
            id: blinkAnim
            running: smoothCursor.visible
            loops: Animation.Infinite
            NumberAnimation { target: smoothCursor; property: "opacity"; to: 1.0; duration: 0 }
            PauseAnimation { duration: 480 }
            NumberAnimation { target: smoothCursor; property: "opacity"; to: 0.15; duration: Theme.reduceMotion ? 0 : 240; easing.type: Easing.InOutSine }
            PauseAnimation { duration: 180 }
            NumberAnimation { target: smoothCursor; property: "opacity"; to: 1.0; duration: Theme.reduceMotion ? 0 : 240; easing.type: Easing.InOutSine }
        }
    }
}
