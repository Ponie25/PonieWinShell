import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Frame.qml
Item {
    anchors.fill: parent
    visible: Look.sq && Look.frameIn > 0
    z: 1000
    Rectangle {
        anchors.fill: parent
        visible: Look.frameOut > 0
        color: "transparent"
        border.width: Look.frameOut
        border.color: "#0b0b0b"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: Look.frameOut
        color: "transparent"
        border.width: Look.frameIn
        border.color: Look.frameColor
    }
}
