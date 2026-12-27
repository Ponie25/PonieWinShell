import QtQuick
import PonieShell.Backend 1.0

// PonieShadowShell f311fd2. Screen and file operations are handled by CaptureBackend.
Item {
    id: sp
    signal finished()
    property int seq: 0
    function showShot(key) {
        seq++
        pins.append({file: key, serial: seq})
        Sfx.play("select")
    }
    function drop(key) {
        for (let i = 0; i < pins.count; i++) {
            if (pins.get(i).serial !== key) continue
            CaptureBackend.action("drop", pins.get(i).file)
            pins.remove(i)
            if (!pins.count) Qt.callLater(finished)
            return
        }
    }
    ListModel { id: pins }
    Instantiator {
        model: pins
        delegate: Window {
            id: pw
            required property string file
            required property int serial
            flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
            color: "transparent"
            visible: true
            onClosing: Qt.callLater(sp.drop, serial)
            readonly property var bounds: CaptureBackend.geometry()
            x: bounds.x + Math.round(px); y: bounds.y + Math.round(py)
            // it starts near the middle, a little further for every pin
            property real px: bounds.width / 2 - width / 2 + (serial % 6) * 28
            property real py: bounds.height / 2 - height / 2 + (serial % 6) * 28
            property real zoom: 1
            readonly property real natW: img.implicitWidth > 0 ? img.implicitWidth / bounds.dpr : 400
            readonly property real natH: img.implicitHeight > 0 ? img.implicitHeight / bounds.dpr : 260
            // never bigger than most of the screen at first
            readonly property real fit: Math.min(1, (bounds.width * 0.6) / Math.max(1, natW), (bounds.height * 0.6) / Math.max(1, natH))
            width: Math.round(natW * fit * zoom) + 16
            height: Math.round(natH * fit * zoom) + 16
            property real alpha: 1
            property real born: 0
            NumberAnimation on born { from: 0; to: 1; duration: Look.motionDuration(420); easing.type: Easing.OutBack; easing.overshoot: 1.3; running: true }

            Rectangle {
                id: frame
                anchors.fill: parent; anchors.margins: 8
                radius: Look.sq ? 0 : 14
                color: "transparent"
                border.width: hov.hovered ? 2 : 1
                border.color: Look.macMode ? (hov.hovered ? Look.macAccent : Look.macLine) : hov.hovered ? Look.accentHi : Qt.rgba(1, 1, 1, 0.18)
                scale: 0.85 + 0.15 * pw.born
                opacity: pw.born * pw.alpha
                clip: true
                HoverHandler { id: hov }
                Image {
                    id: img
                    anchors.fill: parent; anchors.margins: frame.border.width
                    source: "image://frozen/pin/" + pw.file
                    fillMode: Image.PreserveAspectFit
                    smooth: true; mipmap: true; cache: false
                }
                MouseArea {
                    anchors.fill: parent
                    property point at
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: function(m) { at = Qt.point(m.x, m.y) }
                    onPositionChanged: function(m) { if (pressed) { pw.px += m.x - at.x; pw.py += m.y - at.y } }
                    onDoubleClicked: sp.drop(pw.serial)
                    onWheel: function(e) { pw.zoom = Math.max(0.25, Math.min(3, pw.zoom * (Look.notches(e) > 0 ? 1.1 : 0.9))) }
                }
                // pointing at it: copy, see-through, close
                Row {
                    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 8
                    spacing: 6
                    opacity: hov.hovered ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Look.motionDuration(160) } }
                    Repeater {
                        model: [{ i: "content_copy", k: "copy" }, { i: "opacity", k: "alpha" }, { i: "close", k: "close" }]
                        delegate: Rectangle {
                            width: 32; height: 32; radius: Look.sq ? 0 : 16
                            color: Look.macMode ? Qt.alpha(Look.macSurface, bm.containsMouse ? 0.8 : 0.55)
                                 : bm.containsMouse ? Qt.rgba(0, 0, 0, 0.8) : Qt.rgba(0, 0, 0, 0.55)
                            MIcon { anchors.centerIn: parent; size: 16; name: modelData.i; glyph: ""; color: Look.macMode ? Look.macInk : "white" }
                            MouseArea {
                                id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.k === "close") sp.drop(pw.serial)
                                    else if (modelData.k === "alpha") pw.alpha = pw.alpha > 0.9 ? 0.55 : (pw.alpha > 0.5 ? 0.3 : 1)
                                    else CaptureBackend.action("copyPin", pw.file)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
