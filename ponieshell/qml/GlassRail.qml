import QtQuick

// Shared by the volume popover and Control Center. The full hit target
// remains with the host, regardless of track or thumb thickness.
Item {
    id: rail
    required property real position
    required property color ink
    required property color track
    property color trackInk: Look.golden ? Qt.rgba(ink.r, ink.g, ink.b, 0.25) : track
    property bool engaged: false
    property bool muted: false
    property real trackHeight: 4 * Look.sliderThick
    property bool showHandle: true
    readonly property real fraction: Look.golden ? Math.min(1, Math.max(0, position)) : position
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: rail.trackHeight
        radius: height / 2
        color: rail.trackInk
        Rectangle {
            x: 0; height: parent.height
            width: rail.fraction * parent.width
            radius: parent.radius
            color: rail.ink
            opacity: rail.muted ? 0.5 : 1
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: rail.showHandle
            x: rail.fraction * (parent.width - (Look.golden ? width : 0)) - (Look.golden ? 0 : width / 2)
            width: Look.golden ? (rail.engaged ? 24 : 20) : rail.engaged ? 12 : 0
            height: Look.golden ? width - 4 : width
            radius: width / 2
            color: rail.ink
            Behavior on width {
                enabled: Look.motionEnabled
                NumberAnimation {
                    duration: Look.motionDuration(Look.glassSprings ? 260 : 100)
                    easing.type: Look.glassSprings ? Easing.BezierSpline : Easing.Linear
                    easing.bezierCurve: Look.smooth
                }
            }
        }
    }
}
