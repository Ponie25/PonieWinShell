import QtQuick

// Material 3 switch: the handle grows when it is on and shows a check mark.
Rectangle {
    id: sw
    property bool checked: false
    signal toggled(bool value)
    readonly property bool sfxOwn: true     // its own on/off sound, not the click
    width: 52
    height: 32
    radius: M3.sq ? 0 : (16)
    color: M3.mac ? (sw.checked ? M3.selection : M3.track) : sw.checked ? M3.primary : M3.surfaceHighest
    border.width: M3.mac || sw.checked ? 0 : 2
    border.color: M3.outline
    Behavior on color { ColorAnimation { duration: 180 } }

    Rectangle {
        id: knob
        readonly property real d: tm.pressed ? 28 : (M3.mac || sw.checked || Prefs.switchIcons ? 24 : 16)
        width: d; height: d; radius: M3.sq ? 0 : (d / 2)
        anchors.verticalCenter: parent.verticalCenter
        x: M3.mac ? (sw.checked ? sw.width - d - (sw.height - d) / 2 : (sw.height - d) / 2) : sw.checked ? sw.width - d - 4 : (tm.pressed ? 2 : (Prefs.switchIcons ? 4 : 8))
        color: M3.mac ? "#ffffff" : sw.checked ? M3.inkPrimary : M3.outline
        Behavior on x { NumberAnimation { duration: M3.d(M3.bouncy ? 380 : 260); easing.type: M3.mac ? Easing.BezierSpline : M3.bouncy ? Easing.OutBack : Easing.OutCubic; easing.bezierCurve: M3.smooth; easing.overshoot: 1.7 * Prefs.bounce } }
        Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 180 } }
        Icon { anchors.centerIn: parent; name: "check"; glyph: "\uf00c"; size: 14; color: M3.mac ? (M3.lightGlass ? M3.selection : M3.inversePrimary) : M3.primary
            opacity: sw.checked && Prefs.switchIcons ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 160 } } }
        Icon { anchors.centerIn: parent; name: "close"; glyph: "\uf00d"; size: 13; color: M3.mac ? M3.outline : M3.surfaceHighest
            opacity: !sw.checked && Prefs.switchIcons ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 160 } } }
    }
    MouseArea {
        id: tm
        preventStealing: M3.mac
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: { Sfx.play(sw.checked ? "switch-off" : "switch-on"); sw.toggled(!sw.checked) }
    }
}
