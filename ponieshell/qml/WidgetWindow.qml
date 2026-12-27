import QtQuick
import QtQuick.Window

// WidgetWindow @ f311fd2. Keep a small native window even in the editor.
Window {
    required property var host
    id: w
    property string wid: ""
    property var wc: ({})
    property int defX: 100
    property int defY: 100
    property int cw: 300          // natural size of the content
    property int ch: 200
    property bool free: false     // free width and height (visualizer) instead of scaling
    property int defW: 600
    property int defH: 160
    property int bw: 1920
    property int bh: 1080
    property bool widgetActive: true
    property bool draggable: true    // kept for old configs; moving is done in the widget editor
    property bool passive: false  // never takes clicks (visualizer)
    property bool editing: false
    // auto-hide (Settings > Desktop): fades out while windows are open, then the surface goes away
    property bool hidden: false
    property real fk: hidden ? 0 : 1
    // they come back softly (Material 3 emphasized decelerate) and leave a little quicker
    Behavior on fk { enabled: Look.motionEnabled; NumberAnimation { duration: Look.golden ? Look.motionDuration(w.hidden ? 200 : 380) : w.hidden ? 200 : 380; easing.type: Easing.BezierSpline; easing.bezierCurve: w.hidden ? Look.accel : Look.decel } }

    // current look; the editor changes these while you drag
    property real px: defX
    property real py: defY
    property real sc: 1
    property real fw: defW
    property real fh: defH
    property real op: 1
    property real bgv: 1
    property string sty: ""
    property bool flp: false
    property bool dragging: false
    property string vcolor: ""    // visualizer color (accent, gradient, rainbow, mono)
    property bool keys: false     // takes the keyboard when you click it (To-do, Notes)
    property bool typing: false   // a text field in the widget has the keyboard
    // a click anywhere else (the desktop, another window) or Esc ends the typing and gives the keyboard back
    function releaseKeys() { holder.forceActiveFocus() }
    // brightness of the wallpaper behind this widget, and the colors that follow from it
    readonly property real lum: Look.lumAt(px, py, dispW, dispH, bw, bh)
    // the card: its own strength (the editor) times the transparency of all widgets (Settings > Widgets)
    readonly property var pal: WPal { wall: w.lum; k: w.bgv * Look.widgetAlpha }
    readonly property real dispW: free ? fw : cw * sc
    readonly property real dispH: free ? fh : ch * sc

    signal moved(string id, int x, int y)
    default property alias content: inner.data

    // A Loader can retire this window while Qt.callLater(adopt) is pending.
    property bool retiring: false
    Component.onDestruction: retiring = true
    function adopt() {
        if (retiring || dragging) return
        px = wc.x !== undefined ? wc.x : defX
        py = wc.y !== undefined ? wc.y : defY
        sc = wc.scale !== undefined ? wc.scale : 1
        fw = wc.w !== undefined ? wc.w : defW
        fh = wc.h !== undefined ? wc.h : defH
        op = wc.opacity !== undefined ? wc.opacity : 1
        bgv = wc.bg !== undefined ? wc.bg : 1
        sty = wc.style !== undefined ? wc.style : ""
        flp = wc.flip === true
        vcolor = wc.color !== undefined ? wc.color : ""
        fit()
    }
    // V4.95: always all on the screen. A widget saved near an edge that got bigger (another style, a bigger clock)
    // or a smaller screen put part of it off the screen (a clock cut at the top, a card cut at the left)
    function fit() {
        if (dragging || bw <= 0 || bh <= 0) return
        if (dispW < bw) px = Math.max(0, Math.min(bw - dispW, px))
        if (dispH < bh) py = Math.max(0, Math.min(bh - dispH, py))
    }
    onDispWChanged: fitT.restart()
    onDispHChanged: fitT.restart()
    onBwChanged: fitT.restart()
    onBhChanged: fitT.restart()
    Timer { id: fitT; interval: 60; onTriggered: w.fit() }
    onWcChanged: adopt()
    // V4.97: a moment later (a clock that changed its style changed its size, so its default place, which read its
    // style again in the same breath: a binding loop)
    onDefXChanged: Qt.callLater(adopt)
    onDefYChanged: Qt.callLater(adopt)
    onDefWChanged: Qt.callLater(adopt)
    onDefHChanged: Qt.callLater(adopt)
    Component.onCompleted: adopt()
    onActiveChanged: if (!active && typing) releaseKeys()
    transientParent: null
    flags: Qt.FramelessWindowHint | Qt.Tool | (editing ? Qt.WindowStaysOnTopHint : Qt.WindowStaysOnBottomHint)
         | (!keys || editing ? Qt.WindowDoesNotAcceptFocus : 0)
         | (passive || editing ? Qt.WindowTransparentForInput : 0)
    visible: widgetActive && fk > 0.01
    color: "transparent"
    readonly property bool full: false
    readonly property int pad: 56                  // room around the widget for its shadow and the way in
    readonly property int mx: full ? 0 : Math.max(0, Math.round(px) - pad)
    readonly property int my: full ? 0 : Math.max(0, Math.round(py) - pad)
    x: host.screenX + mx
    y: host.screenY + my
    width: w.full ? 0 : Math.max(1, Math.min(bw > 0 ? bw - mx : 1e6, Math.ceil(px - mx + dispW) + pad))
    height: w.full ? 0 : Math.max(1, Math.min(bh > 0 ? bh - my : 1e6, Math.ceil(py - my + dispH) + pad))
    Item {
        id: holder
        visible: w.visible
        readonly property bool widgetHolder: true
        property var cards: []                    // the Card items inside (they add themselves)
        x: w.px - w.mx
        y: w.py - w.my
        width: w.dispW
        height: w.dispH
        opacity: w.op * w.fk
        scale: 0.92 + 0.08 * w.fk
        transform: Translate { y: (1 - w.fk) * 16 }
        Behavior on opacity { enabled: !w.hidden && w.fk > 0.99 && (!Look.golden || Look.motionEnabled); NumberAnimation { duration: Look.golden ? Look.motionDuration(120) : 120 } }

        Item {
            id: inner
            width: w.free ? holder.width : w.cw
            height: w.free ? holder.height : w.ch
            scale: w.free ? 1 : w.sc
            transformOrigin: Item.TopLeft
        }

        // a click on a part of the widget that is not a field ends the typing
        MouseArea { anchors.fill: parent; z: -1; onPressed: function(m) { w.releaseKeys(); m.accepted = false } }
        // widgets are clicked, not dragged: moving and resizing happen in the widget editor only
        SfxTap {}
    }
}
