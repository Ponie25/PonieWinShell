pragma Singleton
import QtQuick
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
    function lumAt(x, y, w, h, sw, sh) {
        const g = lumGrid
        if (!g || g.length < lumW * lumH || sw <= 0 || sh <= 0) return 0.3
        const x0 = Math.max(0, Math.min(lumW - 1, Math.floor(x / sw * lumW)))
        const x1 = Math.max(x0, Math.min(lumW - 1, Math.floor((x + w) / sw * lumW)))
        const y0 = Math.max(0, Math.min(lumH - 1, Math.floor(y / sh * lumH)))
        const y1 = Math.max(y0, Math.min(lumH - 1, Math.floor((y + h) / sh * lumH)))
        let s = 0, n = 0
        for (let j = y0; j <= y1; j++)
            for (let i = x0; i <= x1; i++) { s += g[j * lumW + i]; n++ }
        return n > 0 ? s / n : 0.3
    }
    readonly property bool lite: effCfg.lite === true || ConfigBackend.gaming === true
    readonly property bool minSolid: minCfg.on === true && minCfg.solid === true && (minCfg.v || 1) >= 2
    readonly property bool flat: (lite && effCfg.keep_blur !== true) || minSolid
    property bool covered: false

    // Minimal mode (minimal.json)
    readonly property bool sq: minCfg.on === true
    readonly property string frame: (minCfg.frame === "single" || minCfg.frame === "thin") ? minCfg.frame : "double"
    readonly property real frameOut: sq && frame === "double" ? 1 : 0
    readonly property real frameIn: sq ? (frame === "thin" ? 1 : 2) : 0
    readonly property color frameColor: frame === "thin" ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(accentHi.r, accentHi.g, accentHi.b, 0.85)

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
    readonly property string shape: (typeof appCfg.accentShape === "string" && appCfg.accentShape !== "") ? appCfg.accentShape : "verysunny"
    readonly property bool wavy: appCfg.wavy !== false
    readonly property real waveThick: appCfg.progressThick !== undefined ? Math.max(2, Math.min(8, Number(appCfg.progressThick))) : 4
    readonly property real sliderThick: appCfg.sliderThick !== undefined ? Math.max(0.6, Math.min(1.6, Number(appCfg.sliderThick))) : 1
    readonly property bool switchIcons: appCfg.switchIcons !== false

    // Material 3 motion curves
    readonly property var decel: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var accel: [0.3, 0, 0.8, 0.15, 1, 1]
    readonly property var emph: [0.2, 0, 0, 1, 1, 1]

    // Panel motion from hypr.json (resolved by ponieshell/motion.py)
    readonly property var panelMotion: ConfigBackend.panelMotion
    readonly property bool motionEnabled: panelMotion && panelMotion.enabled !== false && !(lite && effCfg.keep_anim !== true)
    function motionDuration(ms) {
        if (!motionEnabled) return 0
        const sd = panelMotion && panelMotion.slowdown !== undefined ? Number(panelMotion.slowdown) : 1
        return Math.round(ms * sd)
    }

    // Theme accent color (palette.json primary_container)
    property color accent: Vibe.active ? Vibe.tint : ConfigBackend.accentColor
    property bool accentReady: false
    Component.onCompleted: accentReady = true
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
