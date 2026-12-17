pragma Singleton
import QtQuick

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/DashFont.qml
QtObject {
    readonly property bool symbols: Fonts.symbols
    readonly property string sans: Fonts.main
    readonly property string nerd: Fonts.icons
}
