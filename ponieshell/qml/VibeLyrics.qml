import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0
import QtQuick.Effects

Window {
    id: vl
    required property var host
    transientParent: null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnBottomHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "transparent"
    x: host.screenX
    y: host.screenY + host.screenH - height - Math.round(host.screenH * Vibe.lyricsY)
    width: host.screenW
    height: Math.round(lsz * 3.4)
    readonly property real lsz: Vibe.lyricsSize === "small" ? 32 : (Vibe.lyricsSize === "large" ? 60 : 44)
    visible: on || box.opacity > 0.01
    readonly property bool full: ActiveWindowBackend.fullScreen
    readonly property bool on: Player.playing && Lyrics.lines.length > 0 && !full && !Look.lite
    LyricsUser { active: true }

    Item {
        id: box
        anchors.fill: parent
        anchors.leftMargin: parent.width * 0.12; anchors.rightMargin: parent.width * 0.12
        opacity: vl.on ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutCubic } }
        visible: opacity > 0.01
        // a soft shadow under the words, so they read on any wallpaper
        layer.enabled: visible
        layer.effect: MultiEffect { shadowEnabled: true; shadowBlur: 0.9; shadowColor: Qt.rgba(0, 0, 0, 0.7); shadowVerticalOffset: 2; shadowHorizontalOffset: 0 }
        LyricLine {
            anchors.fill: parent
            size: vl.lsz; minSize: Math.round(vl.lsz * 0.6); maxRows: 2
            lift: vl.lsz * 0.55
            sung: Qt.hsla(Look.accentHi.hslHue < 0 ? 0 : Look.accentHi.hslHue, Look.accentHi.hslSaturation, Math.max(0.78, Look.accentHi.hslLightness), 1)
            dim: Qt.rgba(1, 1, 1, 0.42)
            live: vl.on
        }
    }
}
