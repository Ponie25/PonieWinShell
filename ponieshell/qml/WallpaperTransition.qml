import QtQuick

// bin/rice-walls::awww_args @ f311fd2. On niri cursor_spot falls back to center.
Window {
    id: wall
    required property var host
    required property url previous
    required property url next
    required property int duration
    property bool started: false
    property bool applied: false
    property real progress: 0
    readonly property real rate: Look.fps > 0 ? Math.min(120, Look.fps) : 120
    signal ready()
    signal finished()

    title: "PonieShell Wallpaper"
    transientParent: null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnBottomHint
           | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput | Qt.NoDropShadowWindowHint
    color: "transparent"
    screen: host.screen
    x: host.screenX
    y: host.screenY
    width: host.screenW
    height: host.screenH
    visible: before.status === Image.Ready && after.status === Image.Ready
    onFrameSwapped: {
        if (!started && visible) {
            started = true
            ready()
            grow.start()
        }
    }
    onAppliedChanged: if (applied && progress >= 1) finished()
    function checkImages() {
        if (before.status === Image.Error || after.status === Image.Error) ready()
    }
    Image {
        id: before
        anchors.fill: parent
        source: wall.previous
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        autoTransform: true
        cache: false
        onStatusChanged: if (status === Image.Error) Qt.callLater(wall.checkImages)
    }
    Image {
        id: after
        visible: false
        source: wall.next
        asynchronous: true
        autoTransform: true
        cache: false
        onStatusChanged: if (status === Image.Error) Qt.callLater(wall.checkImages)
    }
    ShaderEffect {
        id: reveal
        anchors.fill: parent
        property variant source: after
        property vector2d viewport: Qt.vector2d(width, height)
        property real aspect: after.implicitWidth / Math.max(1, after.implicitHeight)
        property real amount: 0
        fragmentShader: "WallpaperTransition.frag.qsb"
    }
    NumberAnimation {
        id: grow
        target: wall
        property: "progress"
        from: 0
        to: 1
        duration: wall.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.65, 0, 0.35, 1, 1, 1]
        onFinished: {
            reveal.amount = 1
            if (wall.applied) wall.finished()
        }
    }
    FrameAnimation {
        running: grow.running
        property int last: -1
        onTriggered: {
            const frame = Math.floor(elapsedTime * wall.rate)
            if (last !== frame) {
                last = frame
                reveal.amount = wall.progress
            }
        }
    }
}
