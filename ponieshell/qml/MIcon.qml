import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/MIcon.qml
Text {
    id: mi
    property string name: ""
    property string glyph: ""
    property real size: 20
    property bool filled: false
    text: DashFont.symbols ? name : glyph
    font.family: DashFont.symbols ? "Material Symbols Rounded" : DashFont.nerd
    font.pixelSize: DashFont.symbols ? size * 1.12 : size * 0.92
    color: "#F6F5F4"
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
}
