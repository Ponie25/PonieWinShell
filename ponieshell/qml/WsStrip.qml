import QtQuick
import QtQuick.Shapes

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/WsStrip.qml
// All 9 styles (dots, lines, squares, rings, bubbles, numpills, numbers, letters, pacman),
// sliding/stretching drop marker (lx/rx), GPU Pac-Man Shape, 1..maxWs dynamic count, wheel switching.
Item {
    id: wsm
    property var host: null
    readonly property var gp: host ? host.gpal : null
    readonly property bool tonal: !!gp && (Look.golden || host.goo)
    property real h: host ? host.barH : 38
    property bool interactive: true
    property bool shown: true
    readonly property string st: host ? host.wsStyle : "dots"
    readonly property bool pac: st === "pacman"
    readonly property bool dots: st === "dots"
    readonly property bool gen: ["lines", "squares", "rings", "bubbles", "numpills"].indexOf(st) >= 0
    readonly property bool slide: !dots && !pac && st !== "numpills" && (gen || (host && host.goo))
    readonly property color wMid: wsm.tonal ? gp.inkContainer : Qt.rgba(0.965, 0.961, 0.957, 0.62)
    readonly property color wFaint: wsm.tonal ? gp.track : Qt.rgba(0.965, 0.961, 0.957, 0.24)
    readonly property real cw: dots ? 16 : (pac ? 22 : (st === "lines" ? 12 : (st === "bubbles" ? 27 : (st === "numpills" ? 26 : (st === "rings" || st === "squares" ? 20 : 22)))))
    readonly property var ids: host ? Wm.barIds(host.nws) : [1,2,3,4]
    readonly property int count: ids.length
    readonly property int fi: ids.indexOf(host ? host.focusedId : 1)
    readonly property bool fiOk: fi >= 0 && fi < count
    width: wsRow.width
    height: wsm.h

    // ---------- the sliding marker ----------
    readonly property real mw: st === "lines" ? 4 : (st === "squares" ? 14 : (st === "rings" ? 14 : 22))
    readonly property real mh: st === "lines" ? 22 : (st === "squares" ? 14 : (st === "rings" ? 14 : 22))
    property real lx: 0
    property real rx: 0
    property bool placed: false
    readonly property real tl: Math.max(0, fi) * cw + (cw - mw) / 2
    function place() {
        if (!slide || !fiOk || !host) return
        const to = tl
        if (!placed || !Look.motionEnabled || host.wsAnim === "none") {
            mkL.stop(); mkR.stop(); lx = to; rx = to + mw; placed = true; return
        }
        const right = to > lx
        mkL.stop(); mkR.stop()
        mkL.to = to; mkR.to = to + mw
        mkL.duration = right ? host.wsDur * 1.35 : host.wsDur
        mkR.duration = right ? host.wsDur : host.wsDur * 1.35
        mkL.easing.type = right ? Easing.OutCubic : host.wsEase
        mkR.easing.type = right ? host.wsEase : Easing.OutCubic
        mkL.start(); mkR.start()
    }
    onTlChanged: place()
    onSlideChanged: { placed = false; place() }
    onMwChanged: { placed = false; place() }
    Component.onCompleted: place()
    NumberAnimation { id: mkL; target: wsm; property: "lx"; easing.overshoot: 1.6 }
    NumberAnimation { id: mkR; target: wsm; property: "rx"; easing.overshoot: 1.6 }

    Rectangle {
        id: marker
        visible: wsm.slide && wsm.fiOk && wsm.placed
        readonly property real stretch: Math.max(0, Math.min(1, (wsm.rx - wsm.lx - wsm.mw) / wsm.cw))
        x: wsm.lx
        width: Math.max(2, wsm.rx - wsm.lx)
        height: wsm.mh * (1 - 0.22 * stretch)
        anchors.verticalCenter: parent.verticalCenter
        radius: Look.sq ? 0 : (wsm.st === "squares" ? 4 : Math.min(width, height) / 2)
        color: host && (host.goo || wsm.gen) ? host.wsTint(host.focusedId) : Qt.rgba(1, 1, 1, 0.16)
        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: 220 } }
    }

    Row {
        id: wsRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: wsm.dots ? 7 : (st === "numpills" ? 2 : 0)
        readonly property string st: wsm.st
        Repeater {
            model: wsm.count
            delegate: Item {
                id: cell
                readonly property int wid: wsm.ids[index] ?? -1
                readonly property bool act: host ? host.focusedId === wid : false
                readonly property bool occ: host ? host.occupied(wid) : false
                width: (wsm.dots || wsm.st === "numpills") && act ? 40 : wsm.cw
                height: wsm.h
                Behavior on width { enabled: Look.motionEnabled && (wsm.dots || wsm.st === "numpills"); NumberAnimation { duration: host ? host.wsDur : 260; easing.type: host ? host.wsEase : Easing.OutBack; easing.overshoot: 1.4 } }

                // dots
                Rectangle {
                    visible: wsm.dots
                    anchors.centerIn: parent
                    width: parent.width; height: host && host.goo && act ? 22 : (host && host.goo ? 10 : 14); radius: Look.sq ? 0 : (height / 2)
                    Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: host ? host.wsDur : 260; easing.type: host ? host.wsEase : Easing.OutBack; easing.overshoot: 1.4 } }
                    color: wsm.tonal ? (act ? host.wsTint(wid) : (occ ? gp.inkContainer : gp.track))
                                   : (act && host ? host.wsTint(wid) : (occ ? Qt.rgba(0.965, 0.961, 0.957, 0.62) : Qt.rgba(0.965, 0.961, 0.957, 0.24)))
                    Text { anchors.centerIn: parent; rotation: -wsm.rotation; visible: host && host.goo; opacity: act ? 1 : 0; text: String(wid)
                        color: gp ? gp.inkPrimary : "#212121"; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Bold
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: 200 } } }
                    scale: wm.containsMouse && !act ? 1.18 : 1
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: 200 } }
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: 120 } }
                }

                // pacman dots
                Rectangle {
                    visible: wsm.pac
                    anchors.centerIn: parent
                    readonly property real cx: cell.x + cell.width / 2
                    readonly property real pc: pacBox.x + pacBox.width / 2
                    readonly property bool under: Math.abs(cx - pc) < 6
                    readonly property bool eaten: !under && (pacBox.facingLeft ? cx < pacBox.from && cx > pc : cx > pacBox.from && cx < pc)
                    width: occ ? 10 : 6; height: width; radius: Look.sq ? 0 : (width / 2)
                    color: wsm.tonal ? (occ ? gp.primary : gp.fg) : Qt.rgba(0.965, 0.961, 0.957, occ ? 0.95 : 0.6)
                    opacity: under || !pacBox.visible && act ? 0 : (eaten ? 0.22 : 1)
                    scale: under ? 0.2 : (eaten ? 0.7 : (wm.containsMouse ? 1.35 : 1))
                    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: 140 } }
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2 } }
                }

                // letters or numbers
                Text {
                    visible: !wsm.dots && !wsm.pac && !wsm.gen
                    rotation: -wsm.rotation
                    anchors.centerIn: parent
                    text: wsm.st === "numbers" ? String(wid) : String.fromCharCode(64 + wid)
                    font.family: Fonts.main; font.pixelSize: 14; font.weight: act ? Font.Bold : Font.Medium
                    color: wsm.tonal ? (act ? (wsm.slide ? gp.inkPrimary : gp.primary) : (occ ? gp.fg : gp.dim)) : (act && host ? host.fg : (occ ? Qt.rgba(0.965, 0.961, 0.957, 0.9) : Qt.rgba(0.965, 0.961, 0.957, 0.32)))
                    scale: act ? (host && host.goo ? 1 : 1.18) : (wm.containsMouse ? 1.12 : 1)
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: host ? host.wsDur : 260 } }
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: host ? host.wsDur : 260; easing.type: host ? host.wsEase : Easing.OutBack } }
                }

                // lines, squares, rings, bubbles, numpills
                Rectangle {
                    id: gw
                    visible: wsm.gen
                    anchors.centerIn: parent
                    readonly property string st: wsm.st
                    readonly property bool own: st === "numpills"
                    width: st === "lines" ? 4 : (st === "squares" ? 13 : (st === "rings" ? 12 : (st === "bubbles" ? 22 : (act ? 34 : 22))))
                    height: st === "lines" ? (occ ? 15 : 10) : (st === "squares" ? 13 : (st === "rings" ? width : 22))
                    radius: Look.sq ? 0 : (st === "squares" ? 4 : Math.min(width, height) / 2)
                    opacity: act && !own ? 0 : 1
                    color: act && own && host ? host.wsTint(wid)
                         : (st === "rings" || st === "squares" ? (occ && st === "squares" ? wsm.wMid : "transparent")
                         : (st === "bubbles" || st === "numpills" ? (occ && host ? Qt.rgba(host.fg.r, host.fg.g, host.fg.b, 0.14) : (st === "bubbles" && host ? Qt.rgba(host.fg.r, host.fg.g, host.fg.b, 0.05) : "transparent"))
                         : (occ ? wsm.wMid : wsm.wFaint)))
                    border.width: (act && own) || st === "lines" || st === "bubbles" || st === "numpills" ? 0 : (st === "rings" ? (occ ? 3 : 1.5) : (occ ? 0 : 1.5))
                    border.color: occ ? wsm.wMid : wsm.wFaint
                    scale: wm.containsMouse && !act ? 1.15 : 1
                    Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: host ? host.wsDur : 260; easing.type: host ? host.wsEase : Easing.OutBack; easing.overshoot: 1.4 } }
                    Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: host ? host.wsDur : 260; easing.type: host ? host.wsEase : Easing.OutBack; easing.overshoot: 1.4 } }
                    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Math.round((host ? host.wsDur : 260) * 0.6) } }
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: 200 } }
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: 120 } }
                }
                Text {
                    anchors.centerIn: parent
                    visible: gw.visible && (gw.st === "bubbles" || gw.st === "numpills")
                    rotation: -wsm.rotation
                    text: String(wid)
                    font.family: Fonts.main; font.pixelSize: 12; font.weight: act ? Font.Bold : Font.Medium
                    color: act && gp ? gp.inkPrimary : (occ && host ? host.fg : (host ? host.dim : "#aaaaaa"))
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: host ? host.wsDur : 260 } }
                }
                MouseArea { id: wm; anchors.fill: parent; enabled: wsm.interactive; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (host) host.goWs(wid) }
            }
        }
    }

    // ---------- Pac-Man ----------
    Item {
        id: pacBox
        visible: wsm.pac && wsm.fiOk
        width: 18; height: 18
        anchors.verticalCenter: parent.verticalCenter
        readonly property real tx: Math.max(0, wsm.fi) * wsm.cw + (wsm.cw - width) / 2
        property bool facingLeft: false
        property bool placed: false
        property real from: -1
        property real mouth: 30
        function go() {
            if (!wsm.pac || !wsm.fiOk) return
            if (!placed || !Look.motionEnabled) { x = tx; from = tx + width / 2; placed = true; return }
            if (Math.abs(tx - x) < 0.5) return
            facingLeft = tx < x
            from = x + width / 2
            const cells = Math.abs(tx - x) / wsm.cw
            run.stop()
            run.to = tx
            run.duration = Math.round((host && host.wsAnim === "snappy" ? 70 : (host && host.wsAnim === "smooth" ? 150 : 115)) * cells + 120)
            run.start()
        }
        onTxChanged: go()
        Component.onCompleted: go()
        Connections { target: wsm; function onPacChanged() { pacBox.placed = false; pacBox.go() } }
        NumberAnimation { id: run; target: pacBox; property: "x"; easing.type: Easing.InOutSine }
        SequentialAnimation {
            running: run.running
            loops: Animation.Infinite
            NumberAnimation { target: pacBox; property: "mouth"; to: 2; duration: 75; easing.type: Easing.InQuad }
            NumberAnimation { target: pacBox; property: "mouth"; to: 42; duration: 75; easing.type: Easing.OutQuad }
            onRunningChanged: if (!running) settle.restart()
        }
        NumberAnimation { id: settle; target: pacBox; property: "mouth"; to: 30; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            transform: Scale { origin.x: 9; xScale: pacBox.facingLeft ? -1 : 1 }
            ShapePath {
                fillColor: wsm.tonal ? gp.primary : "#F6F5F4"
                strokeColor: "transparent"
                startX: 9; startY: 9
                PathAngleArc { centerX: 9; centerY: 9; radiusX: 9; radiusY: 9; startAngle: pacBox.mouth; sweepAngle: 360 - 2 * pacBox.mouth }
                PathLine { x: 9; y: 9 }
            }
        }
        Rectangle { x: pacBox.facingLeft ? 18 - 9 - 2 : 9; y: 3.5; width: 2.6; height: 2.6; radius: 1.3; color: wsm.tonal ? gp.inkPrimary : "#101012" }
    }

    WheelHandler {
        id: wsWheel
        enabled: wsm.interactive
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real sum: 0
        property bool done: false
        property Timer rest: Timer { interval: 260; onTriggered: { wsWheel.sum = 0; wsWheel.done = false } }
        onWheel: function(e) {
            if (!host) return
            if (e.pixelDelta.y === 0) {
                rest.restart(); sum += e.angleDelta.y
                if (Math.abs(sum) >= 120) { host.goWs(sum > 0 ? "e-1" : "e+1"); sum = 0 }
                return
            }
            rest.restart()
            if (done) return
            sum += e.pixelDelta.y
            if (Math.abs(sum) >= 40) { host.goWs(sum > 0 ? "e-1" : "e+1"); done = true }
        }
    }
}
