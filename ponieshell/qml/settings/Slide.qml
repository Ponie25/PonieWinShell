import QtQuick

Item {
    id: sl
    property real from: 0
    property real to: 1
    property real value: 0
    property real step: 0.01
    property real dragValue: 0
    property bool dragging: false
    readonly property real shown: dragging ? dragValue : (isFinite(value) ? value : from)
    signal released(real v)
    readonly property bool sfxOwn: true     // a soft tick for every step while dragging
    width: 200
    height: Math.max(32, Math.round(30 * Prefs.sliderThick))
    readonly property real pos: to > from ? Math.max(0, Math.min(1, (shown - from) / (to - from))) : 0

    // Material 3 slider: a thick track split by a thin handle, the part before it in your color
    readonly property real hx: (sl.width - (M3.mac ? handle.width : 4)) * sl.pos
    readonly property real trackHeight: M3.mac ? 4 * Prefs.sliderThick : Math.round(14 * Prefs.sliderThick)
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: 0
        width: M3.mac ? sl.hx + handle.width / 2 : Math.max(0, sl.hx - 5)
        height: sl.trackHeight
        radius: M3.sq ? 0 : (height / 2)
        color: M3.selection
        Behavior on width { enabled: !sl.dragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: sl.hx + (M3.mac ? handle.width / 2 : 9)
        width: Math.max(0, sl.width - x)
        height: sl.trackHeight
        radius: M3.sq ? 0 : (height / 2)
        color: M3.mac ? M3.track : M3.surfaceHighest
        Behavior on x { enabled: !sl.dragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        // the end stop
        Rectangle { anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; width: 4; height: 4; radius: M3.sq ? 0 : (2); color: M3.primary; visible: !M3.mac && parent.width > 14 }
    }
    Rectangle {
        id: handle
        width: M3.mac ? (sl.dragging ? 24 : 20) : 4
        height: M3.mac ? width - 4 : Math.round((sl.dragging ? 32 : 28) * Math.max(1, Prefs.sliderThick * 0.9))
        radius: M3.sq ? 0 : M3.mac ? height / 2 : 2
        color: M3.selection
        Behavior on width {
            enabled: M3.mac && Prefs.animate
            NumberAnimation { duration: M3.d(260); easing.type: Easing.BezierSpline; easing.bezierCurve: M3.smooth }
        }
        anchors.verticalCenter: parent.verticalCenter
        x: sl.hx
        Behavior on x { enabled: !sl.dragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: !M3.mac; NumberAnimation { duration: 120 } }
        // the value while you drag
        Rectangle {
            visible: sl.dragging
            anchors.horizontalCenter: parent.horizontalCenter
            y: -34
            width: Math.max(34, vt.implicitWidth + 16); height: 26; radius: M3.sq ? 0 : (13)
            color: M3.ink
            T { id: vt; anchors.centerIn: parent; font.pixelSize: 11; font.bold: true; color: M3.surface
                text: Math.abs(sl.step) >= 1 ? Math.round(sl.shown) : Number(sl.shown).toFixed(2) }
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        // Keep the gesture inside the slider when the page is scrollable.
        preventStealing: true
        // update() also names QQuickItem's repaint slot on Qt 6.
        function updateDragValue(mx) {
            const p = Math.max(0, Math.min(1, mx / sl.width))
            const raw = sl.from + p * (sl.to - sl.from)
            const nv = Math.round(raw / sl.step) * sl.step
            if (nv !== sl.dragValue) Sfx.play("slide")
            sl.dragValue = nv
        }
        onPressed: function(mouse) { sl.dragging = true; updateDragValue(mouse.x) }
        onPositionChanged: function(mouse) { if (sl.dragging) updateDragValue(mouse.x) }
        onCanceled: sl.dragging = false
        onReleased: { sl.dragging = false; sl.released(sl.dragValue) }
    }
}
