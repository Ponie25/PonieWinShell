import QtQuick
import QtQuick.Shapes
import PonieShell.Backend 1.0

Window {
    id: sf
    objectName: "ScreenFrame"
    property var host
    readonly property bool shown: host.framed && host.on && host.shownBar && host.swap < 0.5
    readonly property color fill: host.frameFill
    readonly property real thick: host.bc.frame_width ? Math.max(4, Math.min(20, host.bc.frame_width)) : 8
    readonly property real barH: host.barH
    readonly property bool atBottom: host.atBottom
    readonly property real radius: Look.sq ? 0 : 22
    property real k: 0
    Behavior on k { enabled: Look.motionEnabled; NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }
    readonly property bool live: k > 0.005
    readonly property real t: thick * k
    signal finished()
    transientParent: null
    flags: Qt.FramelessWindowHint | Qt.Tool | Qt.WindowStaysOnBottomHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    x: host.screenX
    y: host.screenY
    width: host.screenW
    height: host.screenH
    visible: live
    color: "transparent"
    function sync() {
        // The horizontal Bar HWND already reserves barKeep.
        AppBarBackend.frameEdges(sf, atBottom, shown ? thick : 0)
        k = shown ? 1 : 0
        if (!shown && !live) finished()
    }
    onLiveChanged: if (!live && !shown) finished()
    onShownChanged: Qt.callLater(sync)
    onAtBottomChanged: Qt.callLater(sync)
    onThickChanged: Qt.callLater(sync)
    Component.onCompleted: sync()
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: sf.fill
            strokeColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            PathSvg {
                path: {
                    const W = sf.width, H = sf.height, t = sf.t
                    const top = sf.atBottom ? t : sf.barH, bot = H - (sf.atBottom ? sf.barH : t)
                    const x0 = t, x1 = W - t, r = Math.max(0, Math.min(sf.radius * sf.k, (x1 - x0) / 2, (bot - top) / 2))
                    // the screen without the bar's strip (the bar draws that), and a rounded hole in it where
                    // the windows are: the hole's top (or bottom) edge is the bar's edge, so its round corners
                    // join the bar
                    const y0 = sf.atBottom ? 0 : sf.barH, y1 = sf.atBottom ? H - sf.barH : H
                    return "M0 " + y0 + " H" + W + " V" + y1 + " H0 Z " +
                           "M" + (x0 + r) + " " + top + " H" + (x1 - r) + " A" + r + " " + r + " 0 0 1 " + x1 + " " + (top + r) +
                           " V" + (bot - r) + " A" + r + " " + r + " 0 0 1 " + (x1 - r) + " " + bot +
                           " H" + (x0 + r) + " A" + r + " " + r + " 0 0 1 " + x0 + " " + (bot - r) +
                           " V" + (top + r) + " A" + r + " " + r + " 0 0 1 " + (x0 + r) + " " + top + " Z"
                }
            }
        }
    }
}
