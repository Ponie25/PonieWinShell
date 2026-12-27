import QtQuick
import PonieShell.Backend 1.0

// Desktop widget "Storage": used and free space of your home disk, with a ring around the disk icon.
Item {
    id: sw
    property var pal: null
    property real bg: 1
    property bool running: true
    readonly property var disk: StatsBackend.stats.disks[0] ?? null
    readonly property real used: disk ? disk.used / 1024 : 0
    readonly property real free: disk ? (disk.total - disk.used) / 1024 : 0
    readonly property real frac: used + free > 0 ? used / (used + free) : 0
    function gb(k) { const g = k / 1048576; return g >= 1000 ? (g / 1024).toFixed(1) + " TB" : Math.round(g) + " GB" }

    Rectangle {
        anchors.fill: parent
        radius: Look.sq ? 0 : (height / 2)
        color: Look.golden ? "transparent" : sw.pal ? (sw.bg > 0.02 ? sw.pal.shapeFill : "transparent") : "#22262a"
        border.width: !Look.golden && sw.pal ? sw.pal.edgeWidth : 0; border.color: sw.pal ? sw.pal.edge : "transparent"
        Loader {
            anchors.fill: parent
            active: Look.golden && !!sw.pal && sw.pal.k > 0.02
            sourceComponent: Card { pal: sw.pal; k: pal?.k ?? 0; radius: height / 2 }
        }
    }
    Column {
        x: 28; anchors.verticalCenter: parent.verticalCenter
        T { text: Tr.t("Used"); font.pixelSize: 11; color: sw.pal ? sw.pal.fg3 : "#8a8a8f" }
        T { kind: "number"; text: sw.gb(sw.used); font.pixelSize: 18; font.weight: Font.DemiBold; color: sw.pal ? sw.pal.fg : "#F6F5F4" }
    }
    Column {
        anchors.right: parent.right; anchors.rightMargin: 28; anchors.verticalCenter: parent.verticalCenter
        T { anchors.right: parent.right; text: Tr.t("Free"); font.pixelSize: 11; color: sw.pal ? sw.pal.fg3 : "#8a8a8f" }
        T { kind: "number"; anchors.right: parent.right; text: sw.gb(sw.free); font.pixelSize: 18; font.weight: Font.DemiBold; color: sw.pal ? sw.pal.fg : "#F6F5F4" }
    }
    Item {
        anchors.centerIn: parent
        width: parent.height - 12; height: width
        WavyArc { anchors.fill: parent; thick: Look.golden ? Look.waveThick : 4; waves: 10; moving: false
            property real f: sw.frac
            Behavior on f { NumberAnimation { duration: Look.golden ? Look.motionDuration(700) : 700; easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
            value: Math.max(0.01, f)
            color: sw.frac > 0.9 ? (Look.golden && sw.pal ? sw.pal.warn : "#ff8a80") : (sw.pal ? sw.pal.primary : "#9ec9bd"); track: sw.pal ? sw.pal.track : Qt.rgba(1, 1, 1, 0.14) }
        Blob { anchors.centerIn: parent; width: parent.width - 16; height: width; kind: Look.shape; color: sw.pal ? sw.pal.chip : Qt.rgba(1, 1, 1, 0.08) }
        MIcon { anchors.centerIn: parent; size: parent.width * 0.32; name: "storage"; glyph: ""; color: sw.pal ? sw.pal.fg : "#F6F5F4" }
    }
}
