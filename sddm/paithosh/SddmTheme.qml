pragma Singleton
import QtQuick

QtObject {
    id: root

    // Core Monochrome OLED Palette (4-Step Dark Elevation Ladder)
    property color pillBg: "#000000"
    property color surfaceBg: "#0b0b0c"
    property color surfaceRaised: "#101012"
    property color text: "#ffffff"
    property color accent: "#ffffff"
    property color accentFg: "#000000"

    readonly property color cardBg: Qt.rgba(text.r, text.g, text.b, activePreset === "OLED Pure" ? 0.08 : 0.09)
    readonly property color cardHover: Qt.rgba(text.r, text.g, text.b, activePreset === "OLED Pure" ? 0.14 : 0.15)
    readonly property color borderSubtle: Qt.rgba(text.r, text.g, text.b, 0.15)
    readonly property color textSub: Qt.rgba(text.r, text.g, text.b, 0.60)
    readonly property color textMuted: Qt.rgba(text.r, text.g, text.b, 0.45)

    // Earned Semantic Status Accents
    readonly property color ok: "#30d158"
    readonly property color info: "#0a84ff"
    readonly property color danger: "#ff453a"
    readonly property color dangerText: "#ff6961"
    readonly property color warn: "#ff9f0a"

    // Two-Font Typography Contract
    property string fontSans: "Open Sans"
    property string fontMono: "JetBrains Mono"

    // Island Dimensions & Spatial Rhythm
    property int islandHeight: 54
    property int islandRadius: 26
    property int topOffsetRest: 12
    property int topOffsetHover: 16
    property int splitGap: 14

    // Motion Curves (Zero Dead Animations)
    property bool reduceMotion: false
    property real speedMultiplier: 1.0
    readonly property int springMs: reduceMotion ? 110 : Math.max(80, Math.round(420 / speedMultiplier))
    readonly property int smoothMs: reduceMotion ? 90 : Math.max(60, Math.round(320 / speedMultiplier))
    readonly property real springOvershoot: reduceMotion ? 0.0 : 1.35
    readonly property int motionEasing: reduceMotion ? Easing.OutCubic : Easing.OutBack

    property string activePreset: "OLED Pure"

    function applyPreset(name) {
        const key = String(name || "OLED Pure");
        if (key === "Nord Frost") {
            activePreset = "Nord Frost";
            pillBg = "#1a1f29";
            surfaceBg = "#212734";
            surfaceRaised = "#293040";
            text = "#eceff4";
            accent = "#88c0d0";
            accentFg = "#141a24";
        } else if (key === "Mica Monochrome") {
            activePreset = "Mica Monochrome";
            pillBg = "#141416";
            surfaceBg = "#1b1b1e";
            surfaceRaised = "#232327";
            text = "#f2f2f4";
            accent = "#d4d4d8";
            accentFg = "#111113";
        } else if (key === "Mica Dark") {
            activePreset = "Mica Dark";
            pillBg = "#121418";
            surfaceBg = "#161920";
            surfaceRaised = "#1d212a";
            text = "#eef2f9";
            accent = "#a8c7fa";
            accentFg = "#0b1220";
        } else if (key === "Catppuccin Mocha") {
            activePreset = "Catppuccin Mocha";
            pillBg = "#1e1e2e";
            surfaceBg = "#181825";
            surfaceRaised = "#313244";
            text = "#cdd6f4";
            accent = "#cba6f7";
            accentFg = "#11111b";
        } else if (key === "Adaptive") {
            activePreset = "Adaptive";
            pillBg = "#0d1216";
            surfaceBg = "#10161c";
            surfaceRaised = "#161e26";
            text = "#edf6f5";
            accent = "#80cbc4";
            accentFg = "#071a18";
        } else {
            activePreset = "OLED Pure";
            pillBg = "#000000";
            surfaceBg = "#0b0b0c";
            surfaceRaised = "#101012";
            text = "#ffffff";
            accent = "#ffffff";
            accentFg = "#000000";
        }
    }
}
