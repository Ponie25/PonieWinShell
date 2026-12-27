pragma Singleton
import QtQuick
import "LiquidGlass/Motion.js" as Motion
import "LiquidGlass/material.js" as Material
import PonieShell.Backend 1.0

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Look.qml
// Wired live to ConfigBackend (~/.config/rice/*.json).
QtObject {
    id: look

    readonly property var minCfg: ConfigBackend.minimalConfig
    readonly property var effCfg: ConfigBackend.effectsConfig
    readonly property var shCfg: ConfigBackend.shadowsConfig
    readonly property var appCfg: ConfigBackend.settingsAppConfig

    readonly property var desktop: ConfigBackend.desktopConfig
    readonly property bool blur: desktop.widgetBlur !== false
    readonly property real widgetAlpha: Number.isFinite(desktop.widgetOpacity) ? Math.max(0.2, Math.min(1, desktop.widgetOpacity)) : 1
    property var lumGrid: []
    property int lumW: 64
    property int lumH: 36
    // Use the strongest opposing sample under text, so a bright stripe
    // behind one word isn't lost in the mean of a large dark panel.
    function glassTone(origin, w, h, screen, dark) {
        return lumAt(origin.x, origin.y, w, h, screen.width, screen.height, true, dark)
    }
    function lumAt(x, y, w, h, sw, sh, peak, dark) {
        const g = lumGrid
        if (!g || g.length < lumW * lumH || sw <= 0 || sh <= 0) return peak ? 1 : 0.3
        const x0 = Math.max(0, Math.min(lumW - 1, Math.floor(x / sw * lumW)))
        const x1 = Math.max(x0, Math.min(lumW - 1, Math.floor((x + w) / sw * lumW)))
        const y0 = Math.max(0, Math.min(lumH - 1, Math.floor(y / sh * lumH)))
        const y1 = Math.max(y0, Math.min(lumH - 1, Math.floor((y + h) / sh * lumH)))
        let s = 0, n = 0
        for (let j = y0; j <= y1; j++)
            for (let i = x0; i <= x1; i++) {
                const l = g[j * lumW + i]
                if (peak) s = Math.max(s, dark ? l : 1 - l)
                else { s += l; n++ }
            }
        if (peak) return s
        return n > 0 ? s / n : 0.3
    }
    readonly property bool lite: effCfg.lite === true || ConfigBackend.gaming === true
    readonly property bool minSolid: minCfg.on === true && minCfg.solid === true && (minCfg.v || 1) >= 2
    readonly property bool flat: (lite && effCfg.keep_blur !== true) || minSolid
    property bool covered: false
    // Appearance remains active when effects are suspended.
    readonly property bool macMode: appCfg.shellTheme === "liquid" || appCfg.shellTheme === "golden"
    readonly property bool liquid: macMode && !flat && !sq && !lite
    readonly property string colorMode: ConfigBackend.colorMode
    readonly property var macPalette: Material.macPalette(colorMode, Qt.styleHints.colorScheme === Qt.ColorScheme.Light, liveGlass)
    readonly property bool macLight: macMode && macPalette.light
    readonly property color macSurface: macPalette.surface
    readonly property color macInk: macPalette.ink
    readonly property color macDim: macPalette.dim
    readonly property color macFaint: macPalette.faint
    readonly property color macCard: macPalette.card
    readonly property color macHover: macPalette.hover
    readonly property color macLine: macPalette.line
    readonly property color macAccent: Material.macAccent(accent, macLight)
    readonly property color macAccentInk: Material.macAccentInk(macAccent)
    function toggleMacMode() {
        return macMode && ConfigBackend.save("color_mode", "", JSON.stringify(macLight ? "dark" : "light"))
    }
    // Older profiles store "liquid". It now selects the same visual mode without a migration write.
    readonly property bool golden: liquid
    readonly property bool liveGlass: golden && !reduceGlass && appCfg.liveGlass === true
    readonly property real liveSolid: Material.liveSolidity(appCfg.liveSolid)
    readonly property real glassTint: Material.glassTint(appCfg.glassTint)
    readonly property bool glassSprings: golden && appCfg.glassSprings !== false
    readonly property color systemBlue: "#007aff"
    readonly property color systemGreen: "#34c759"
    readonly property int defaultGlassOpacity: Math.round(Material.systemBackdropOpacity * 100)
    readonly property real glassOpacity: {
        if (reduceGlass) return 1
        const percent = appCfg.glassOpacity
        return (Number.isFinite(percent) ? Math.max(0, Math.min(100, percent)) : defaultGlassOpacity) / 100
    }
    readonly property bool reduceGlass: appCfg.reduceGlass === true
    property int wallRevision: 0
    readonly property url glassWall: {
        const revision = wallRevision
        return liquid ? ConfigBackend.wallpapers.currentUrl() : ""
    }
    property Connections glassUpdates: Connections {
        target: ConfigBackend.wallpapers
        function onChanged() {
            look.wallRevision++
            if (look.macMode) ConfigBackend.wallpapers.refreshAccent()
        }
    }

    // Minimal mode (minimal.json)
    readonly property bool sq: minCfg.on === true
    readonly property string frame: (minCfg.frame === "single" || minCfg.frame === "thin") ? minCfg.frame : "double"
    readonly property real frameOut: sq && frame === "double" ? 1 : 0
    readonly property real frameIn: sq ? (frame === "thin" ? 1 : 2) : 0
    readonly property color frameColor: macMode ? macLine : frame === "thin" ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(accentHi.r, accentHi.g, accentHi.b, 0.85)

    property string theme: "google"
    readonly property bool adapt: desktop.widgetAdapt !== false

    // Shell shadows (shadows.json)
    readonly property bool shadowsAll: shCfg.enabled !== false
    readonly property bool shadowBar: shCfg.bar !== false
    readonly property bool shadowPanels: shCfg.panels !== false
    readonly property bool shadowWidgets: shCfg.widgets !== false
    readonly property bool shadowNotif: shCfg.notifications !== false
    readonly property real shadowSize: shCfg.size !== undefined ? Number(shCfg.size) : 18
    readonly property real shadowStrength: shCfg.strength !== undefined ? Number(shCfg.strength) / 100.0 : 0.45
    readonly property bool shadows: shadowsAll && !flat && !sq && !(lite && effCfg.keep_shadows !== true)

    // Components (settings-app.json)
    readonly property string shape: liquid && !golden ? "circle" : (typeof appCfg.accentShape === "string" && appCfg.accentShape !== "") ? appCfg.accentShape : "verysunny"
    readonly property bool wavy: (golden || !liquid) && appCfg.wavy !== false
    readonly property real waveThick: appCfg.progressThick !== undefined ? Math.max(2, Math.min(8, Number(appCfg.progressThick))) : 4
    readonly property real sliderThick: appCfg.sliderThick !== undefined ? Math.max(0.6, Math.min(1.6, Number(appCfg.sliderThick))) : 1
    readonly property bool switchIcons: appCfg.switchIcons !== false

    function settle(t) { return glassSprings ? Motion.spring(t) : Motion.smooth(t) }
    // A popover grows from an icon-sized footprint, including on reversal.
    readonly property real sourceHeight: {
        try { return JSON.parse(ConfigBackend.barConfigJson).height || 38 }
        catch (e) { return 38 }
    }
    // Account for the peak of the existing spring on each side of the
    // swapchain. Leave all legacy window rectangles unchanged.
    readonly property real popoverOvershoot: {
        if (!glassSprings || !motionEnabled) return 0
        // The Qt spline stays inside its control hull, but can extend
        // beyond the analytic response used by settle().
        let peak = Motion.spring(Math.PI / Motion.frequency)
        for (let i = 1; i < Motion.springCurve.length; i += 2)
            peak = Math.max(peak, Motion.springCurve[i])
        return peak - 1
    }
    function popoverPad(width, height, travel) {
        return Math.ceil((Math.max(width, height) + travel) * popoverOvershoot)
    }
    readonly property real trayPad: {
        if (!golden || !shadows || !shadowPanels) return 16
        const size = shadowSize * 0.8
        return Math.max(16, Math.ceil(size + Math.round(size * 0.25) + 10))
    }
    function popoverScale(progress, extent) {
        const from = Math.min(1, sourceHeight / Math.max(1, extent))
        return from + (1 - from) * progress
    }
    readonly property var smooth: glassSprings ? Motion.springCurve : Motion.curve
    // Preserve the existing curves in the other themes.
    readonly property var decel: liquid ? smooth : [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var accel: [0.3, 0, 0.8, 0.15, 1, 1]
    readonly property var emph: liquid ? smooth : [0.2, 0, 0, 1, 1, 1]

    // Panel motion from hypr.json (resolved by ponieshell/motion.py)
    readonly property var panelMotion: ConfigBackend.panelMotion
    readonly property bool motionEnabled: panelMotion && panelMotion.enabled !== false && !(lite && effCfg.keep_anim !== true)
    function motionDuration(ms) {
        if (!motionEnabled) return 0
        const sd = panelMotion && panelMotion.slowdown !== undefined ? Number(panelMotion.slowdown) : 1
        return Math.round(ms * sd)
    }

    // Theme accent color (palette.json primary_container)
    readonly property color themeAccent: macMode && ConfigBackend.wallpapers.wallpaperAccent
        ? ConfigBackend.wallpapers.wallpaperAccent : ConfigBackend.accentColor
    property color accent: Vibe.active ? Vibe.tint : themeAccent
    property bool accentReady: false
    onMacModeChanged: if (accentReady && macMode) ConfigBackend.wallpapers.refreshAccent()
    Component.onCompleted: {
        accentReady = true
        if (macMode) ConfigBackend.wallpapers.refreshAccent()
    }
    Behavior on accent { enabled: look.accentReady && look.motionEnabled; ColorAnimation { duration: 700; easing.type: Easing.InOutCubic } }

    property int fps: 30

    readonly property color accentHi: Qt.hsla(
        accent.hslHue < 0 ? 0 : accent.hslHue,
        accent.hslSaturation < 0.08 ? accent.hslSaturation : Math.max(0.42, Math.min(0.85, accent.hslSaturation)),
        Math.max(0.7, Math.min(0.82, accent.hslLightness)),
        1
    )

    function notches(e) {
        if (e.pixelDelta && e.pixelDelta.y !== 0) return e.pixelDelta.y / 50
        return e.angleDelta.y / 120
    }
}
