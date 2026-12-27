pragma Singleton
import QtQuick
import "../LiquidGlass/Motion.js" as GlassMotion
import "../LiquidGlass/material.js" as Material

// The colors of Settings, in the spirit of Material 3: tonal surfaces and one key color taken from your theme
// (the accent of Theme / your wallpaper). Every part of Settings reads them from here.
QtObject {
    id: m
    readonly property bool golden: ["golden", "liquid"].includes(ShellConfig.settingsAppConfig.shellTheme)
    readonly property bool glassChosen: golden
    readonly property bool liveChosen: golden && ShellConfig.settingsAppConfig.liveGlass === true
    readonly property bool liveGlass: liquid && liveChosen && !reduceGlass
    readonly property real liveSolid: Material.liveSolidity(ShellConfig.settingsAppConfig.liveSolid)
    readonly property real glassTint: Material.glassTint(ShellConfig.settingsAppConfig.glassTint)
    readonly property bool glassSprings: golden && ShellConfig.settingsAppConfig.glassSprings !== false
    readonly property bool liquid: glassChosen && !sq && !ShellConfig.effectsConfig.lite && !ShellConfig.gaming
    readonly property bool mac: golden && liquid
    readonly property int defaultGlassOpacity: Math.round(Material.systemBackdropOpacity * 100)
    readonly property real glassOpacity: {
        if (reduceGlass) return 1
        const percent = ShellConfig.settingsAppConfig.glassOpacity
        return (Number.isFinite(percent) ? Math.max(0, Math.min(100, percent)) : defaultGlassOpacity) / 100
    }
    readonly property bool reduceGlass: ShellConfig.settingsAppConfig.reduceGlass === true
    property int wallRevision: 0
    readonly property url glassWall: {
        const revision = wallRevision
        return ShellConfig.wallpapers.currentUrl()
    }
    property Connections glassUpdates: Connections {
        target: ShellConfig.wallpapers
        function onChanged() {
            m.wallRevision++
            if (!inShell && m.golden) ShellConfig.wallpapers.refreshAccent()
        }
    }
    onGoldenChanged: if (!inShell && golden) ShellConfig.wallpapers.refreshAccent()
    Component.onCompleted: if (!inShell && golden) ShellConfig.wallpapers.refreshAccent()
    readonly property string seed: golden
        ? (ShellConfig.vibeAccent || ShellConfig.wallpapers.wallpaperAccent || ShellConfig.accentColor)
        : ShellConfig.accentColor
    readonly property var minimal: ShellConfig.minimalConfig
    readonly property bool sq: minimal.on === true
    readonly property string frame: minimal.frame || "double"
    readonly property bool minSolid: sq && minimal.solid === true && (minimal.v || 1) >= 2

    function rgb(c) { const q = Qt.color(c); return [q.r, q.g, q.b] }
    function mix(a, b, k) { const x = rgb(a), y = rgb(b); return Qt.rgba(x[0] + (y[0] - x[0]) * k, x[1] + (y[1] - x[1]) * k, x[2] + (y[2] - x[2]) * k, 1) }
    function lum(c) { const x = rgb(c); return 0.299 * x[0] + 0.587 * x[1] + 0.114 * x[2] }
    function alpha(c, a) { const x = rgb(c); return Qt.rgba(x[0], x[1], x[2], a) }
    // the key color, light enough to read on the dark surfaces
    function lift(c, target) { let k = 0; while (k < 0.9 && lum(mix(c, "#ffffff", k)) < target) k += 0.05; return mix(c, "#ffffff", k) }

    readonly property var macPalette: Material.macPalette(ShellConfig.colorMode, Qt.styleHints.colorScheme === Qt.ColorScheme.Light, liveGlass)
    readonly property bool lightGlass: golden && macPalette.light
    readonly property color primary: golden ? Material.macAccent(seed, lightGlass) : lift(seed, 0.62)
    readonly property color inkPrimary: golden ? Material.macAccentInk(primary) : mix(seed, "#000000", 0.82)
    readonly property color selection: primary
    readonly property color selectionInk: inkPrimary
    readonly property color primaryContainer: golden ? alpha(selection, 0.14) : mix(primary, "#151718", 0.68)
    readonly property color inkPrimaryC: golden ? ink : mix(primary, "#ffffff", 0.55)
    readonly property color secondaryContainer: golden ? alpha(ink, 0.10) : mix(primary, "#1b1d1e", 0.8)
    readonly property color inkSecondaryC: golden ? ink : mix(primary, "#ffffff", 0.7)
    readonly property color tertiary: lift(mix(seed, "#e8a87c", 0.55), 0.6)

    // surfaces: near black with a hint of the key color, each container a step lighter
    // RustyMacOS ui.rs Theme::new, shared with the shell.
    readonly property color surface: golden ? macPalette.surface : mix("#111213", seed, 0.035)
    readonly property color surfaceLow: lightGlass ? "#F6F5F4" : mix("#17181a", seed, 0.04)
    readonly property color surfaceC: lightGlass ? "#ECEDEE" : mix("#1f2023", seed, 0.055)
    readonly property color surfaceHigh: lightGlass ? "#E5E3E3" : mix("#292a2e", seed, 0.065)
    readonly property color surfaceHighest: lightGlass ? "#D7DBE2" : mix("#333539", seed, 0.075)
    readonly property color ink: golden ? macPalette.ink : "#E5E3E3"
    readonly property color inkDim: golden ? macPalette.dim : "#B6B8BA"
    readonly property color outline: "#8C8F92"
    readonly property color outlineVariant: lightGlass ? "#B6B8BA" : "#3B3E42"
    readonly property color error: lightGlass ? "#93000A" : "#FFB4AB"
    // The window owns one backdrop. Inset controls share its colour
    // and never start a separate DWM blur for each settings row.
    readonly property color inset: reduceGlass ? surfaceC : golden ? macPalette.card : alpha(ink, 0.06)
    readonly property color insetHover: reduceGlass ? surfaceHigh : alpha(lightGlass ? "#ffffff" : ink, lightGlass ? 0.75 : 0.12)
    readonly property color hairline: alpha(ink, mac ? 0.12 : 0.10)
    readonly property color track: alpha(ink, 0.25)
    // more roles for Appearance > Colors
    readonly property color secondary: mix(primary, "#c8c8c8", 0.45)
    readonly property color tertiaryContainer: mix(tertiary, "#151718", 0.68)
    readonly property color inkTertiaryC: mix(tertiary, "#ffffff", 0.6)
    readonly property color errorContainer: "#93000A"
    readonly property color inkErrorC: "#FFDAD6"
    readonly property color surfaceLowest: lightGlass ? "#ffffff" : mix("#0c0d0e", seed, 0.03)
    readonly property color surfaceBright: lightGlass ? "#ffffff" : mix("#38393c", seed, 0.08)
    readonly property color inverseSurface: "#E3E2E2"
    readonly property color inversePrimary: mix(seed, "#000000", 0.35)
    // the little stage behind live previews
    readonly property color stageTop: mix(surfaceHigh, primary, 0.14)
    readonly property color stageBottom: surfaceLow

    // shape: corner sizes
    readonly property real shapeK: Prefs.cornerScale
    readonly property int rS: Math.round(10 * shapeK)
    readonly property int rM: Math.round(16 * shapeK)
    readonly property int rL: Math.round(24 * shapeK)
    readonly property int rXL: Math.round(30 * shapeK)
    // Rows next to each other join into one group (Material 3 Expressive, like the settings of Android 16):
    // true when the nearest shown item before (d = -1) or after (d = 1) the host in its Column is a row too.
    // Repeaters and empty spacers are skipped; anything else (a title, a card) ends the group.
    function near(h, d) {
        if (!h || !h.parent) return false
        const p = h.parent
        if (p.spacing === undefined || p.layoutDirection !== undefined) return false
        const c = p.children
        let i = -1
        for (let k = 0; k < c.length; k++) if (c[k] === h) { i = k; break }
        if (i < 0) return false
        for (let k = i + d; k >= 0 && k < c.length; k += d) {
            const s = c[k]
            if (!s || !s.visible) continue
            if (s.joinable === true) return true
            if (s.width === 0 || s.height === 0) continue
            return false
        }
        return false
    }
    // the corners of a grouped row: round at the ends of a group, small inside it
    readonly property int rRowOut: mac ? rM : Math.round(22 * shapeK)
    readonly property int rRowIn: mac ? 0 : Math.round(6 * shapeK)
    readonly property int rowGap: mac ? 0 : 3
    // motion: Material's emphasized curve, or a small spring (Settings > Motion)
    readonly property var emph: [0.2, 0, 0, 1, 1, 1]
    readonly property var smooth: glassSprings && Prefs.bounce > 0 && Prefs.motion === "expressive" ? GlassMotion.springCurve : GlassMotion.curve
    readonly property bool bouncy: (!liquid || (mac && glassSprings && Prefs.bounce > 0)) && Prefs.motion === "expressive"
    function d(ms) { return Math.round(ms / Prefs.motionSpeed) }
    readonly property int springy: bouncy ? Easing.OutBack : Easing.OutCubic
}
