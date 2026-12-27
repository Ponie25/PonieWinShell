import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/WavyLine.qml
Item {
    id: wl
    property real value: 0
    property bool moving: true
    property bool wavy: Look.wavy
    property real thick: Look.waveThick
    property color color: "#9ec9bd"
    property color track: Qt.rgba(1, 1, 1, 0.14)
    property bool handle: true
    property bool seekable: false
    signal moved(real v)
    implicitHeight: 18
    property real phase: 0
    readonly property real shown: drag.pressed ? drag.v : value
    readonly property bool flatRail: Look.liquid && !(Look.golden && wavy)
    Timer {
        interval: Look.fps > 0 ? Math.max(50, Math.round(1000 / Look.fps)) : 50
        repeat: true
        running: wl.visible && wl.moving && wl.wavy && (!Look.golden || (wl.shown > 0 && wl.shown < 1)) && Look.motionEnabled && !Look.lite
        onTriggered: wl.phase = (Date.now() % 1600) / 1600 * Math.PI * 2
    }
    onPhaseChanged: cv.requestPaint()
    onShownChanged: cv.requestPaint()
    onThickChanged: cv.requestPaint()
    onWavyChanged: cv.requestPaint()
    onTrackChanged: if (Look.golden && !flatRail) cv.requestPaint()
    onColorChanged: cv.requestPaint()
    onWidthChanged: cv.requestPaint()
    GlassRail {
        anchors.fill: parent
        visible: wl.flatRail
        trackHeight: Look.golden ? wl.thick : 4 * Look.sliderThick
        showHandle: !Look.golden || wl.handle
        position: Math.max(0, Math.min(1, wl.shown))
        ink: wl.color
        track: wl.track
        engaged: wl.handle && wl.seekable && (drag.pressed || drag.containsMouse)
    }
    Canvas {
        id: cv
        visible: !wl.flatRail
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const c = getContext("2d"); c.reset()
            const w = width, mid = height / 2, t = wl.thick
            const f = Math.max(0, Math.min(1, wl.shown))
            const hx = Look.golden ? t / 2 + (w - t) * f : Math.max(t / 2, (w - t) * f)
            const gap = wl.handle ? 7 : 4
            c.lineCap = "round"; c.lineWidth = t
            if (hx + gap + t < w - t / 2) {
                c.strokeStyle = wl.track
                c.beginPath(); c.moveTo(hx + gap + t / 2, mid); c.lineTo(w - t / 2, mid); c.stroke()
                c.fillStyle = wl.color
                c.beginPath(); c.arc(w - t / 2, mid, Math.max(1.5, t / 2 - 0.5), 0, Math.PI * 2); c.fill()
            }
            const amp = wl.wavy ? Math.min(mid - t / 2 - 1, 2.2 + t * 0.45) * Math.sin(Math.PI * f) : 0
            const wlen = 20 + t * 2.5
            c.strokeStyle = wl.color
            c.beginPath()
            for (let x = t / 2; x <= hx - (wl.handle ? gap : 0); x += 2) {
                const y = mid + amp * Math.sin(x / wlen * Math.PI * 2 - wl.phase)
                if (x === t / 2) c.moveTo(x, y); else c.lineTo(x, y)
            }
            c.stroke()
            if (wl.handle) {
                c.lineWidth = Math.max(3, t)
                c.beginPath(); c.moveTo(hx, mid - height / 2 + 2); c.lineTo(hx, mid + height / 2 - 2); c.stroke()
            }
        }
    }
    MouseArea {
        id: drag
        anchors.fill: parent
        anchors.topMargin: -6; anchors.bottomMargin: -6
        enabled: wl.seekable
        hoverEnabled: Look.golden
        cursorShape: wl.seekable ? Qt.PointingHandCursor : Qt.ArrowCursor
        property real v: 0
        function at(x) { return Math.max(0, Math.min(1, x / width)) }
        onPressed: function(m) { v = at(m.x) }
        onPositionChanged: function(m) { if (pressed) v = at(m.x) }
        onReleased: wl.moved(v)
    }
}
