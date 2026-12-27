import QtQuick
import PonieShell.Backend 1.0

// Desktop widget "Gauge": one number in a soft shape (pentagon, cookie, flower ...) with a wavy ring that
// fills up: CPU, RAM, GPU, CPU temperature or battery. Settings > Desktop > Edit widgets: shape and value.
Item {
    id: gw
    property var pal: null
    property real bg: 1
    property bool running: true
    property string shape: "pentagon"
    property string metric: "cpu"
    property real val: 0                 // 0 .. 100
    property string big: "0"
    property string unit: "%"
    property string label: "CPU"
    property string sym: "\uf4bc"
    readonly property color fill: pal ? pal.primary : "#F6F5F4"
    readonly property color ink: pal ? pal.fg : "#F6F5F4"

    function take(j) {
        if (metric === "ram") { val = j.ram; big = String(j.ram); unit = "%"; label = "RAM · " + j.ramu + " GB"; sym = "\udb80\udf5b" }
        else if (metric === "gpu") { val = j.gpu; big = String(j.gpu); unit = "%"; label = j.gtemp ? "GPU · " + j.gtemp + "°" : "GPU"; sym = "\udb82\udcae" }
        else if (metric === "temp") { val = Math.min(100, j.temp); big = j.temp ? String(j.temp) : "–"; unit = "°C"; label = "CPU heat"; sym = "\uf2c9" }
        else { val = j.cpu; big = String(j.cpu); unit = "%"; label = j.temp ? "CPU · " + j.temp + "°" : "CPU"; sym = "\uf4bc" }
    }
    // one rice-stats for the whole shell (Stats.qml)
    required property var st
    function updateMetric() {
        if (!running || !st) return
        if (metric === "gpu" && st.gpu === null) { val = 0; big = "–"; unit = ""; label = "GPU"; return }
        if (metric !== "battery") { take(st); return }
        const n = PowerBackend.hasBatt ? PowerBackend.battPct : NaN
        const p = ["", PowerBackend.charging ? "Charging" : "Battery"]
        gw.val = isNaN(n) ? 0 : n; gw.big = isNaN(n) ? "–" : String(n); gw.unit = "%"
        gw.label = p[1] === "Charging" ? "Charging" : "Battery"; gw.sym = p[1] === "Charging" ? "\udb80\udc84" : "\udb80\udc79"
    }
    onStChanged: updateMetric()
    onRunningChanged: updateMetric()
    onMetricChanged: updateMetric()
    Timer { interval: 20000; repeat: true; triggeredOnStart: true; running: gw.running && gw.metric === "battery"; onTriggered: gw.updateMetric() }

    readonly property bool water: shape === "water"
    // A straight Golden arc needs a new texture only when data or ink changes.
    readonly property bool golden: Look.golden
    onGoldenChanged: (water ? liquid : ring).requestPaint()
    readonly property color ringTrack: pal ? pal.track : Qt.rgba(1, 1, 1, 0.13)
    onRingTrackChanged: if (Look.golden && !water) ring.requestPaint()
    onFillChanged: if (Look.golden) (water ? liquid : ring).requestPaint()
    onWaterChanged: if (Look.golden) (water ? liquid : ring).requestPaint()
    // water: a pentagon that fills up like a glass, the surface a slow wave
    Item {
        id: glass
        anchors.fill: parent
        visible: gw.water
        Blob { id: glassBg; widgetPalette: gw.water ? gw.pal : null; anchors.fill: parent; kind: "pentagon"; color: gw.pal ? (gw.bg > 0.02 ? gw.pal.shapeFill : "transparent") : "#2b2d31" }
        Canvas {
            id: liquid
            anchors.fill: parent
            property real lv: gw.val
            property real ph: 0
            Behavior on lv { NumberAnimation { duration: Look.golden ? Look.motionDuration(900) : 900; easing.type: Easing.OutCubic } }
            Timer { interval: Look.golden && Look.fps > 0 ? Math.max(50, Math.round(1000 / Look.fps)) : 50; repeat: true; running: gw.running && gw.water && !Look.lite && (!Look.golden || (Look.motionEnabled && !Look.covered)); onTriggered: liquid.ph = (Date.now() % 3000) / 3000 * Math.PI * 2 }  // 20 a second (V4.96; 30 since V4.84)
            onLvChanged: requestPaint(); onPhChanged: requestPaint()
            renderStrategy: Canvas.Cooperative
            onPaint: {
                const c = getContext("2d"); c.reset()
                // clip to the glass (the same pentagon as its background)
                glassBg.trace(c, width, height, 1)
                c.clip()
                const cy = height / 2, R = Math.min(width, height) / 2 - 1
                const top = cy - R * 0.9, bot = cy + R * 0.91
                const level = bot - (bot - top) * Math.max(0.03, Math.min(1, lv / 100))
                c.beginPath(); c.moveTo(0, height)
                for (let x = 0; x <= width; x += 4) c.lineTo(x, level + 4 * Math.sin(x / width * Math.PI * 2 + ph))
                c.lineTo(width, height); c.closePath()
                c.fillStyle = gw.pal ? gw.pal.primary : "#9ec9bd"
                c.fill()
            }
        }
    }
    // the shape, turning very slowly
    Blob {
        id: blob
        visible: !gw.water
        anchors.fill: parent
        kind: gw.shape
        widgetPalette: gw.water ? null : gw.pal
        color: gw.pal ? (gw.bg > 0.02 ? gw.pal.cardColor : "transparent") : "#2b2d31"
        line: gw.pal ? gw.pal.edge : "transparent"
        lineWidth: gw.pal && gw.pal.edgeWidth > 0 ? gw.pal.edgeWidth : 0
        SlowSpin { turn: 360; period: 120000; running: gw.running && !Look.lite && gw.shape !== "circle" && (!Look.golden || (!gw.water && !Look.covered && (gw.pal?.k ?? 0) > 0.02)) }
    }
    // the ring
    Canvas {
        id: ring
        visible: !gw.water
        anchors.centerIn: parent
        width: parent.width * 0.7; height: width
        property real v: gw.val
        readonly property bool wavy: Look.wavy
        readonly property real stroke: Look.golden ? Look.waveThick : Math.max(4, width * 0.045)
        onWavyChanged: if (Look.golden) requestPaint()
        onStrokeChanged: if (Look.golden) requestPaint()
        property real ph: 0
        Behavior on v { NumberAnimation { duration: Look.golden ? Look.motionDuration(700) : 700; easing.type: Easing.OutCubic } }
        Timer { interval: Look.golden && Look.fps > 0 ? Math.max(50, Math.round(1000 / Look.fps)) : 50; repeat: true; running: gw.running && !Look.lite && (!Look.golden || (!gw.water && ring.wavy && ring.v > 0 && ring.v < 100 && Look.motionEnabled && !Look.covered)); onTriggered: ring.ph = (Date.now() % 2400) / 2400 * Math.PI * 2 }  // 20 a second (V4.96; 30 since V4.84)
        onVChanged: requestPaint()
        onPhChanged: requestPaint()
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const c = getContext("2d")
            c.reset()
            const cx = width / 2, cy = height / 2, r = width / 2 - 8
            const t = ring.stroke
            const len = Math.PI * 2 * Math.max(Look.golden ? 0 : 0.005, Math.min(1, v / 100))
            const start = -Math.PI / 2
            c.lineCap = "round"; c.lineWidth = t
            c.strokeStyle = gw.ringTrack
            if (Look.golden && len <= 0) {
                c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2); c.stroke()
                return
            }
            if (v < 99 && (!Look.golden || len + 2 * 0.32 < Math.PI * 2)) { c.beginPath(); c.arc(cx, cy, r, start + len + 0.32, start + Math.PI * 2 - 0.32); c.stroke() }
            c.strokeStyle = gw.fill
            c.beginPath()
            const n = Math.max(10, Math.round(len * r / 2.5)), amp = (ring.wavy ? 2.2 : 0) * Math.sin(Math.PI * Math.min(1, v / 100))
            for (let i = 0; i <= n; i++) {
                const a = start + len * i / n
                const rr = r + amp * Math.sin(a * 10 - ph)
                const x = cx + rr * Math.cos(a), y = cy + rr * Math.sin(a)
                if (i === 0) c.moveTo(x, y); else c.lineTo(x, y)
            }
            c.stroke()
        }
    }
    // water: the name above, the number over the surface
    Column {
        visible: gw.water
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.27
        spacing: -2
        T { anchors.horizontalCenter: parent.horizontalCenter; text: gw.label.split(" · ")[0]; font.pixelSize: Math.round(gw.width * 0.075); color: gw.pal ? gw.pal.fg2 : "#c8c8cc" }
        T { kind: "number"; anchors.horizontalCenter: parent.horizontalCenter; text: gw.big + gw.unit; font.pixelSize: Math.round(gw.width * 0.16); font.weight: Font.Bold
            color: gw.val > 55 ? (gw.pal ? gw.pal.inkOn : "#10201c") : gw.ink }
    }
    Column {
        visible: !gw.water
        anchors.centerIn: parent
        spacing: 0
        T { kind: "icon"; anchors.horizontalCenter: parent.horizontalCenter; text: gw.sym; font.pixelSize: Math.round(gw.width * 0.08); color: gw.pal ? gw.pal.fg3 : "#8a8a8f" }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            T { kind: "number"; text: gw.big; font.pixelSize: Math.round(gw.width * 0.22); font.weight: Font.DemiBold; color: gw.ink }
            T { kind: "number"; text: gw.unit; font.pixelSize: Math.round(gw.width * 0.09); color: gw.pal ? gw.pal.fg2 : "#c8c8cc"; anchors.baseline: parent.children[0].baseline }
        }
        T { anchors.horizontalCenter: parent.horizontalCenter; text: gw.label; font.pixelSize: Math.round(gw.width * 0.065); font.weight: Font.Medium; color: gw.pal ? gw.pal.fg2 : "#c8c8cc" }
    }
}
