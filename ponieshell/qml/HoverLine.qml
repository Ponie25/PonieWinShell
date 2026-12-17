import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/HoverLine.qml
Rectangle {
    property bool on: false
    property real full: 16
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    y: parent ? Math.round(parent.height / 2 + 13) : 0
    height: 2
    radius: Look.sq ? 0 : 1
    width: on ? full : 4
    color: "#F6F5F4"
    opacity: on ? 0.9 : 0
    Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(240); easing.type: Easing.OutCubic } }
    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
}
