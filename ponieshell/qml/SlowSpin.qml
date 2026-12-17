import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/SlowSpin.qml
Item {
    id: sp
    property bool running: true
    property int period: 30000
    property real turn: 360
    visible: false
    width: 0; height: 0
    Timer {
        interval: Look.fps > 0 ? Math.round(1000 / Look.fps) : 1000
        repeat: true
        running: sp.running && sp.parent !== null && Look.fps > 0 && Look.motionEnabled && !Look.sq && !Look.lite
        onTriggered: sp.parent.rotation = (sp.parent.rotation + sp.turn * interval / sp.period) % 360
    }
    RotationAnimator {
        target: sp.parent
        from: sp.parent ? sp.parent.rotation : 0
        to: (sp.parent ? sp.parent.rotation : 0) + sp.turn
        duration: sp.period
        loops: Animation.Infinite
        running: sp.running && sp.parent !== null && Look.fps === 0 && Look.motionEnabled && !Look.sq && !Look.lite
    }
}
