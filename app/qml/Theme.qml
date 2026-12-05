import QtQuick

QtObject {
    required property bool dark
    required property bool animations
    property int effectsMode: 0
    property int visualMode: 0
    readonly property bool refined: effectsMode > 0
    readonly property bool expressive: effectsMode >= 2
    readonly property bool mixedEffects: effectsMode === 3
    readonly property bool glow: visualMode > 0
    readonly property bool layeredGlow: visualMode === 2
    readonly property bool mixedVisuals: visualMode === 3

    function luckAccent(tier) {
        switch (tier) {
        case "超级大欧皇":
        case "超级大非酋":
            return 2
        case "！？欧欧？！":
        case "！？非非？！":
            return 1
        default:
            return 0
        }
    }

    readonly property color canvas: dark ? "#151724" : "#f4f4fa"
    readonly property color chrome: dark ? "#191b2a" : "#fafaff"
    readonly property color titlebar: dark ? "#2c2843" : "#e9e1f8"
    readonly property color titlebarLine: dark ? "#4e456a" : "#cfc2e9"
    readonly property color surface: dark ? "#1d2032" : "#fdfdff"
    readonly property color raised: dark ? "#262a40" : "#eeedf7"
    readonly property color line: dark ? "#383c54" : "#d9d8e8"
    readonly property color ink: dark ? "#f2f1fc" : "#25233b"
    readonly property color muted: dark ? "#b9bdd6" : "#595a73"
    readonly property color accent: dark ? "#c6bbff" : "#563a9f"
    readonly property color accentInk: dark ? "#211940" : "#ffffff"
    readonly property color accentHover: dark ? "#d9d0ff" : "#483086"
    readonly property color accentPressed: dark ? "#b4a7f2" : "#412c79"
    readonly property color wash: dark ? "#312a4c" : "#ebe5fb"
    readonly property color heroStart: dark ? "#292542" : "#f0ecff"
    readonly property color heroEnd: dark ? "#332b50" : "#e5ddf8"
    readonly property color danger: dark ? "#ffb9c4" : "#8e3147"
    readonly property color dangerWash: dark ? "#4c293b" : "#f9e6ec"
    readonly property color success: dark ? "#a6dfc5" : "#22664e"
    readonly property color logBookmark: dark ? "#8dd8f6" : "#075e88"
    readonly property color logMedal: dark ? "#ffbc8a" : "#903b19"
    readonly property color logWarning: dark ? "#f1d384" : "#785611"
}
