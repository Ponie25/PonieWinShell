import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/MoonMark.qml
Item {
    id: logo
    property real size: 140
    property bool running: visible
    property bool intro: false
    property bool extras: true
    property color moonTop: "#ffffff"
    property color moonBottom: "#b9bfd8"
    property color glowColor: "#cfd6ff"
    readonly property string colorKey: "" + moonTop + moonBottom + glowColor
    property real reveal: intro ? 0 : 1
    readonly property bool activeMotion: logo.running && Look.motionEnabled && !Look.lite

    width: size
    height: size

    function replay() { reveal = 0; revealAnim.restart() }
    NumberAnimation {
        id: revealAnim
        target: logo; property: "reveal"; from: 0; to: 1
        duration: Look.motionDuration(1500); easing.type: Easing.OutCubic
    }
    Component.onCompleted: if (intro && visible) revealAnim.start()
    onVisibleChanged: if (intro && visible && reveal === 0 && !revealAnim.running) revealAnim.start()

    Canvas {
        property string ck: logo.colorKey; onCkChanged: requestPaint()
        id: glow
        anchors.centerIn: parent
        width: logo.size * 1.25
        height: width
        opacity: 0.85 * logo.reveal
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const g = ctx.createRadialGradient(width / 2, height / 2, 0, width / 2, height / 2, width / 2)
            const c = logo.glowColor
            g.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.3))
            g.addColorStop(0.45, Qt.rgba(c.r, c.g, c.b, 0.1))
            g.addColorStop(1, Qt.rgba(c.r, c.g, c.b, 0))
            ctx.fillStyle = g
            ctx.fillRect(0, 0, width, height)
        }
        SequentialAnimation on scale {
            running: logo.activeMotion; loops: Animation.Infinite
            NumberAnimation { from: 0.92; to: 1.06; duration: 3800; easing.type: Easing.InOutSine }
            NumberAnimation { from: 1.06; to: 0.92; duration: 3800; easing.type: Easing.InOutSine }
        }
    }

    Item {
        id: moonBox
        anchors.fill: parent
        property real bob: 0
        property real sway: 0
        transform: [
            Translate { y: moonBox.bob * logo.size },
            Rotation {
                origin.x: logo.size / 2; origin.y: logo.size / 2
                angle: moonBox.sway - 50 * (1 - logo.reveal)
            }
        ]
        scale: 0.55 + 0.45 * logo.reveal
        opacity: Math.min(1, logo.reveal * 1.6)
        SequentialAnimation on bob {
            running: logo.activeMotion; loops: Animation.Infinite
            NumberAnimation { from: -0.018; to: 0.018; duration: 3400; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.018; to: -0.018; duration: 3400; easing.type: Easing.InOutSine }
        }
        SequentialAnimation on sway {
            running: logo.activeMotion; loops: Animation.Infinite
            NumberAnimation { from: -5; to: 5; duration: 6200; easing.type: Easing.InOutSine }
            NumberAnimation { from: 5; to: -5; duration: 6200; easing.type: Easing.InOutSine }
        }
        Canvas {
            property string ck: logo.colorKey; onCkChanged: requestPaint()
            id: moon
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const ctx = getContext("2d")
                const s = width
                ctx.reset()
                const cx = s * 0.5, cy = s * 0.5, R = s * 0.30
                const g = ctx.createLinearGradient(cx - R, cy - R, cx + R, cy + R)
                g.addColorStop(0, logo.moonTop)
                g.addColorStop(1, logo.moonBottom)
                ctx.fillStyle = g
                ctx.beginPath()
                ctx.arc(cx, cy, R, 0, Math.PI * 2)
                ctx.fill()
                ctx.globalCompositeOperation = "destination-out"
                ctx.fillStyle = "#000000"
                ctx.beginPath()
                ctx.arc(cx + s * 0.124, cy - s * 0.074, s * 0.258, 0, Math.PI * 2)
                ctx.fill()
                ctx.globalCompositeOperation = "source-over"
            }
        }
    }

    component Sparkle: Item {
        id: sp
        property real px: 0.5
        property real py: 0.5
        property real r: 0.05
        property real peak: 1
        property int period: 2400
        property int delay: 0
        property int order: 0
        property real tw: 1
        readonly property real popIn: Math.max(0, Math.min(1, (logo.reveal - 0.45 - order * 0.08) / 0.25))
        width: logo.size * r * 2
        height: width
        x: logo.size * px - width / 2
        y: logo.size * py - height / 2
        opacity: sp.peak * sp.tw * sp.popIn
        scale: (0.75 + 0.25 * sp.tw) * (0.3 + 0.7 * sp.popIn)
        Canvas {
            property string ck: logo.colorKey; onCkChanged: requestPaint()
            anchors.fill: parent
            antialiasing: true
            onPaint: {
                const ctx = getContext("2d")
                const w = width, c = w / 2, k = w * 0.11
                ctx.reset()
                ctx.fillStyle = "#ffffff"
                ctx.beginPath()
                ctx.moveTo(c, 0)
                ctx.lineTo(c + k, c - k); ctx.lineTo(w, c); ctx.lineTo(c + k, c + k)
                ctx.lineTo(c, w); ctx.lineTo(c - k, c + k); ctx.lineTo(0, c); ctx.lineTo(c - k, c - k)
                ctx.closePath()
                ctx.fill()
            }
        }
        SequentialAnimation on tw {
            running: logo.activeMotion; loops: Animation.Infinite
            PauseAnimation { duration: sp.delay }
            NumberAnimation { from: 1; to: 0.25; duration: sp.period; easing.type: Easing.InOutSine }
            NumberAnimation { from: 0.25; to: 1; duration: sp.period; easing.type: Easing.InOutSine }
        }
    }
    Sparkle { visible: logo.extras; px: 0.755; py: 0.455; r: 0.062; period: 1900; delay: 0; order: 0 }
    Sparkle { visible: logo.extras; px: 0.86; py: 0.64; r: 0.034; period: 2600; delay: 500; order: 1; peak: 0.8 }
    Sparkle { visible: logo.extras; px: 0.8; py: 0.16; r: 0.045; period: 2200; delay: 900; order: 2; peak: 0.85 }
    Sparkle { visible: logo.extras; px: 0.14; py: 0.22; r: 0.04; period: 2900; delay: 300; order: 3; peak: 0.7 }
    Sparkle { visible: logo.extras; px: 0.12; py: 0.74; r: 0.03; period: 2400; delay: 1200; order: 4; peak: 0.6 }
    Sparkle { visible: logo.extras; px: 0.46; py: 0.07; r: 0.026; period: 3100; delay: 700; order: 5; peak: 0.55 }
    Sparkle { visible: logo.extras; px: 0.56; py: 0.92; r: 0.028; period: 2700; delay: 1500; order: 6; peak: 0.55 }
}
