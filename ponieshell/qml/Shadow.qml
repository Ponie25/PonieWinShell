import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Shadow.qml
Item {
    id: sh
    property real radius: 20
    property bool on: Look.shadows
    property real size: Look.shadowSize
    property real strength: Look.shadowStrength
    property real offsetY: Math.round(size * 0.25)
    readonly property real amp: Look.blur ? Math.min(strength * 0.16, 0.026) : strength * 0.16
    visible: on && strength > 0.01
    Repeater {
        model: sh.visible ? 6 : 0
        delegate: Rectangle {
            readonly property real k: (index + 1) / 6
            x: -sh.size * k
            y: -sh.size * k + sh.offsetY
            width: sh.width + 2 * sh.size * k
            height: sh.height + 2 * sh.size * k
            radius: Look.sq ? 0 : (sh.radius + sh.size * k)
            color: Qt.rgba(0, 0, 0, sh.amp * (1 - k * 0.8))
        }
    }
}
