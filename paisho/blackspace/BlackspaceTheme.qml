pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root

    // OLED Pure 4-step elevation ladder (strictly self-contained)
    readonly property color pillBg: "#000000"
    readonly property color surfaceBg: "#0b0b0c"
    readonly property color surfaceRaised: "#101012"
    readonly property color cardBg: Qt.rgba(1, 1, 1, 0.08)
    readonly property color cardHover: Qt.rgba(1, 1, 1, 0.14)
    readonly property color borderSubtle: Qt.rgba(1, 1, 1, 0.14)

    readonly property color text: "#ffffff"
    readonly property color textSub: Qt.rgba(1, 1, 1, 0.60)
    readonly property color textMuted: Qt.rgba(1, 1, 1, 0.45)
    readonly property color accent: "#ffffff"
    readonly property color accentFg: "#000000"

    // Earned semantic accents
    readonly property color danger: "#ff453a"
    readonly property color dangerText: "#ff6961"
    readonly property color warn: "#ff9f0a"
    readonly property color ok: "#30d158"

    // Two-font typography contract
    readonly property string fontSans: "Open Sans"
    readonly property string fontMono: "JetBrains Mono"

    // Dynamic Island geometry & motion curves
    readonly property int islandHeight: 54
    readonly property int islandRadius: 26
    readonly property int topOffsetRest: 12
    readonly property int springMs: 420
    readonly property int smoothMs: 320
    readonly property real springOvershoot: 1.35
}
