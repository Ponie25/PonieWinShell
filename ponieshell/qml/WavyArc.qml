import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/WavyArc.qml
Item {
    id: wa
    property real value: 0
    property bool moving: true
    property bool wavy: Look.wavy
    property real thick: Look.waveThick
    property color color: "#9ec9bd"
    property color track: Qt.rgba(1, 1, 1, 0.12)
    property real waves: 14
    property real phase: 0
    Timer {
        interval: Look.fps > 0 ? Math.max(50, Math.round(1000 / Look.fps)) : 50
        repeat: true
        running: wa.visible && wa.moving && wa.wavy && (!Look.golden || (wa.value > 0 && wa.value < 1)) && Look.motionEnabled && !Look.lite
        onTriggered: wa.phase = (Date.now() % 2200) / 2200 * Math.PI * 2
    }
    onPhaseChanged: cv.requestPaint()
    onValueChanged: cv.requestPaint()
    onThickChanged: cv.requestPaint()
    onWavyChanged: cv.requestPaint()
    onTrackChanged: cv.requestPaint()
    onColorChanged: cv.requestPaint()
    Canvas {
        id: cv
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const c = getContext("2d"); c.reset()
            const t = wa.thick, amp = wa.wavy ? 1.6 + t * 0.35 : 0
            const cx = width / 2, cy = height / 2, r = Math.min(width, height) / 2 - t / 2 - amp - 1
            if (r <= 0) return
            const f = Math.max(Look.golden ? 0 : 0.004, Math.min(1, wa.value)), s = -Math.PI / 2, len = Math.PI * 2 * f
            c.lineCap = "round"; c.lineWidth = t
            if (Look.golden && f <= 0) {
                c.strokeStyle = wa.track
                c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2); c.stroke()
                return
            }
            if (f < 0.99 && (!Look.golden || len + 2 * 0.22 < Math.PI * 2)) {
                c.strokeStyle = wa.track
                c.beginPath(); c.arc(cx, cy, r, s + len + 0.22, s + Math.PI * 2 - 0.22); c.stroke()
            }
            c.strokeStyle = wa.color
            c.beginPath()
            const n = Math.max(12, Math.round(len * r / 2))
            for (let i = 0; i <= n; i++) {
                const a = s + len * i / n
                const k = Math.min(1, i / n * 8, (1 - i / n) * 8)
                const rr = r + amp * k * Math.sin(a * wa.waves - wa.phase)
                const x = cx + rr * Math.cos(a), y = cy + rr * Math.sin(a)
                if (i === 0) c.moveTo(x, y); else c.lineTo(x, y)
            }
            c.stroke()
        }
    }
}
