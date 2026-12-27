import QtQuick
import PonieShell.Backend 1.0

// VolumeOsd.qml @ f311fd2. No activation or input interception.
Window {
    required property var host
    transientParent: null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    x: host.screenX + (host.screenW - width) / 2
    y: host.screenY + host.screenH - height - 110
    width: 280; height: 56
    color: "transparent"
    id: osd
    NPal { id: sqPal; backgroundTone: surfaceGlass.backgroundTone; theme: "shell"; alpha: 0.94 }
    readonly property real vol: Vol.level
    readonly property bool muted: Vol.muted
    readonly property bool micMuted: Vol.micMuted
    property bool ready: false          // nothing shows while the shell starts
    Timer { running: true; interval: 2500; onTriggered: osd.ready = true }
    property bool mic: false            // showing the microphone instead of the speakers
    property bool shown: false
    property real t: 0
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(180); easing.type: Easing.OutCubic } }
    onShownChanged: t = shown ? 1 : 0
    property bool islandTakes: false    // the Dynamic bar's island shows it instead
    function pop(isMic) { if (!ready || islandTakes) return; mic = isMic; shown = true; hideTimer.restart() }
    Timer { id: hideTimer; interval: 1400; onTriggered: osd.shown = false }
    onVolChanged: pop(false)
    onMutedChanged: pop(false)
    onMicMutedChanged: pop(true)
    Connections {
        target: AudioBackend
        function onOutputChanged() { osd.ready = false; settle.restart() }
    }
    Timer { id: settle; interval: 600; onTriggered: osd.ready = true }

    visible: shown || t > 0.01

    Rectangle {
        id: osdBg
        ShellGlass { id: surfaceGlass; sampleInk: Look.golden; dark: !Look.golden || !sqPal.light; materialRole: "menu" }
        Frame { }      // V4.98 Minimal mode
        anchors.fill: parent
        radius: Look.sq ? 0 : (height / 2)
        color: Look.golden ? sqPal.surface : Look.sq ? sqPal.minSurface : Qt.rgba(0.05, 0.05, 0.05, Look.flat ? 1 : 0.62)
        border.width: Look.golden && surfaceGlass.painted ? 0 : 1; border.color: Look.golden ? sqPal.line : Qt.rgba(1, 1, 1, 0.09)
        opacity: osd.t
        scale: 0.9 + 0.1 * osd.t
        MIcon {
            x: 20; anchors.verticalCenter: parent.verticalCenter; size: 22; color: Look.golden ? sqPal.fg : "#F6F5F4"
            name: osd.mic ? (osd.micMuted ? "mic_off" : "mic") : (osd.muted ? "volume_off" : (osd.vol < 0.34 ? "volume_mute" : (osd.vol < 0.67 ? "volume_down" : "volume_up")))
            glyph: String.fromCodePoint(osd.mic ? (osd.micMuted ? 0xF036D : 0xF036C) : (osd.muted ? 0xF0581 : (osd.vol < 0.34 ? 0xF057F : (osd.vol < 0.67 ? 0xF0580 : 0xF057E))))
        }
        // speakers: a bar and the percent; microphone: on / off
        Item {
            visible: !osd.mic
            x: 56; width: parent.width - 56 - 70; height: parent.height
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Look.golden ? 6 * Look.sliderThick : 6; radius: Look.golden ? height / 2 : Look.sq ? 0 : (3); color: Look.golden ? sqPal.track : Qt.rgba(1, 1, 1, 0.14) }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(Look.golden ? 0 : 6, parent.width * Math.min(1, osd.vol)); height: Look.golden ? 6 * Look.sliderThick : 6; radius: Look.golden ? height / 2 : Look.sq ? 0 : (3)
                color: Look.golden ? Qt.rgba(sqPal.fg.r, sqPal.fg.g, sqPal.fg.b, osd.muted ? 0.35 : 1) : osd.muted ? Qt.rgba(1, 1, 1, 0.35) : "#F6F5F4"
                Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(110); easing.type: Easing.OutCubic } } }
        }
        Text {
            visible: !osd.mic
            anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter
            text: osd.muted ? Tr.t("Muted") : Math.round(osd.vol * 100) + "%"
            color: Look.golden ? sqPal.fg : "#F6F5F4"; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold
        }
        Text {
            visible: osd.mic
            x: 56; anchors.verticalCenter: parent.verticalCenter
            text: osd.micMuted ? Tr.t("Microphone off") : Tr.t("Microphone on")
            color: Look.golden ? sqPal.fg : "#F6F5F4"; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold
        }
    }
}
