import QtQuick

// Shared notification and control center palette.
QtObject {
    id: np
    property string theme: "shell"
    property real alpha: 0.9

    readonly property bool mono: Look.accent.hslHue < 0 || Look.accent.hslSaturation < 0.1
    readonly property real hue: Look.accent.hslHue < 0 ? 0.55 : Look.accent.hslHue
    readonly property real sat: mono ? 0 : Math.max(0.35, Math.min(0.85, Look.accent.hslSaturation))
    // Use the same light-background threshold as WPal.decide().
    property real backgroundTone: -1
    readonly property bool adaptiveLight: Look.golden && theme === "shell" && !Look.reduceGlass && backgroundTone > 0.58
    // When supplied, this is the luminance after compositing the chosen
    // material. Keep the user's palette even when the text has to invert.
    property real inkTone: -1
    readonly property bool light: inkTone >= 0 ? inkTone > 0.58 : theme === "white" || adaptiveLight
    // One alpha per surface, applied to the lens or its fallback, never both.
    readonly property real a: Look.flat || (Look.liquid && Look.reduceGlass) ? 1 : alpha

    readonly property color primary: light ? Qt.hsla(hue, sat, 0.36, 1) : Qt.hsla(hue, sat, 0.78, 1)
    readonly property color inkPrimary: light ? "#ffffff" : Qt.hsla(hue, Math.min(sat, 0.5), 0.13, 1)
    readonly property color container: light ? Qt.hsla(hue, sat * 0.5, 0.86, 1) : Qt.hsla(hue, sat * (theme === "tinted" ? 0.55 : 0.35), 0.25, 1)
    readonly property color inkContainer: light ? Qt.hsla(hue, sat, 0.2, 1) : Qt.hsla(hue, sat * 0.6, 0.88, 1)

    readonly property color surface: theme === "shell" && Look.sq ? minSurface : baseSurface
    // A user-selected palette supplies the RGB channels. The lens already owns the alpha.
    readonly property var lensColor: Look.golden && theme !== "shell" ? surface : null
    readonly property color baseSurface: {
        if (macPalette) return Qt.alpha(light ? "#f6f6f8" : "#1e1e20", a)
        switch (theme) {
        case "black": return Qt.rgba(0, 0, 0, a)
        case "graphite": return Qt.rgba(0.16, 0.16, 0.17, a)
        case "slate": return Qt.hsla(0.6, 0.22, 0.17, a)
        case "white": return Qt.rgba(0.96, 0.96, 0.965, a)
        case "tinted": return Qt.hsla(hue, mono ? 0 : sat * 0.55, 0.17, a)
        default: return Qt.hsla(hue, mono ? 0 : 0.12, 0.1, a)
        }
    }
    readonly property color minSurface: light ? baseSurface : Qt.hsla(hue, mono ? 0 : sat * 0.42, 0.17, a)

    property real cardAlpha: 1
    readonly property color cardBase: light ? Qt.rgba(1, 1, 1, 1) : Qt.lighter(Qt.rgba(surface.r, surface.g, surface.b, 1), theme === "tinted" || (theme === "shell" && Look.sq) ? 1.45 : 1.75)
    readonly property color card: Qt.rgba(cardBase.r, cardBase.g, cardBase.b, Look.flat ? 1 : cardAlpha)
    readonly property color cardHi: light ? Qt.hsla(hue, sat * 0.3, 0.9, 1) : Qt.lighter(card, 1.3)
    // RustyMacOS ui.rs Theme::new. Keep explicit user palettes and their contrasts.
    readonly property bool macPalette: Look.golden && theme === "shell"
    readonly property color fg: macPalette ? Qt.alpha(light ? "black" : "white", 0.90) : light ? "#13151A" : "#FAFBFF"
    readonly property color dim: macPalette ? Qt.alpha(fg, 0.72) : Look.liquid ? fg : light ? "#414650" : "#D7DBE2"
    readonly property color track: light ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.12)
    // Reinforce the sheet's text contrast. A white control track under
    // white body text washes it out on the brightest parts of the wall.
    readonly property color inset: light ? Qt.rgba(1, 1, 1, track.a) : Qt.rgba(0, 0, 0, track.a)
    readonly property color line: Look.liquid ? track : light ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.06)
}
