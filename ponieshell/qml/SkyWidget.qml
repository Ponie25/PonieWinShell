import QtQuick
import PonieShell.Backend 1.0

// Desktop widget "Sky": the weather as a tilted pill: a big sun, moon or cloud and the temperature.
// Follows Settings > Language & region for °C or °F (rice-weather).
Item {
    id: sk
    property var pal: null
    property real bg: 1
    property bool running: true
    readonly property var parts: (StatsBackend.weather.short ?? "").trim().split("|")
    readonly property string cond: parts[0] || ""
    readonly property string temp: (parts[1] || "--").replace("+", "").replace(/°[CF]/, "°")
    property var now: new Date()
    readonly property bool night: now.getHours() >= 19 || now.getHours() < 6
    function icon(c) {
        const s = c.toLowerCase()
        if (s.indexOf("thunder") >= 0) return ["thunderstorm", ""]
        if (s.indexOf("snow") >= 0 || s.indexOf("sleet") >= 0 || s.indexOf("ice") >= 0) return ["weather_snowy", ""]
        if (s.indexOf("rain") >= 0 || s.indexOf("drizzle") >= 0 || s.indexOf("shower") >= 0) return ["rainy", ""]
        if (s.indexOf("fog") >= 0 || s.indexOf("mist") >= 0) return ["foggy", ""]
        if (s.indexOf("cloud") >= 0 || s.indexOf("overcast") >= 0) return [night ? "nights_stay" : "partly_cloudy_day", ""]
        return night ? ["bedtime", ""] : ["sunny", ""]
    }

    Timer { interval: 1200000; running: sk.running; repeat: true; triggeredOnStart: true; onTriggered: { sk.now = new Date(); StatsBackend.refreshWx(false) } }
    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: parent.width * 0.92; height: parent.height * 0.56
        radius: Look.sq ? 0 : (height / 2)
        rotation: -38
        // mapRectToScene() would register the bounding box of this tilted pill.
        // Keep the tint, edge and shadow in the pill's own coordinate system.
        readonly property bool golden: Look.golden && !!sk.pal
        color: golden ? sk.pal.goldenFill : sk.pal ? (sk.bg > 0.02 ? sk.pal.shapeFill : "transparent") : "#22262a"
        border.width: golden ? (sk.pal.k <= 0.02 ? 0 : sk.pal.theme === "outline" ? sk.pal.edgeWidth : 1) : sk.pal ? sk.pal.edgeWidth : 0
        border.color: golden && sk.pal.theme !== "outline" ? sk.pal.goldenEdge : sk.pal ? sk.pal.edge : "transparent"
        Shadow {
            z: -1
            anchors.fill: parent
            radius: pill.radius
            on: pill.golden && sk.pal.goldenAlpha > 0 && Look.shadows && Look.shadowWidgets && !Look.reduceGlass
            size: Look.shadowSize * 0.8
            strength: Look.shadowStrength * 0.16 * (sk.pal?.goldenAlpha ?? 0)
        }
    }
    MIcon {
        x: parent.width * 0.16; y: parent.height * 0.42
        size: parent.width * 0.26
        filled: true
        name: sk.icon(sk.cond)[0]; glyph: sk.icon(sk.cond)[1]
        color: sk.pal ? sk.pal.fg : "#F6F5F4"
    }
    T {
        kind: "number"
        x: parent.width * 0.52; y: parent.height * 0.2
        text: sk.temp
        font.pixelSize: Math.round(parent.width * 0.17); font.weight: Font.DemiBold
        color: sk.pal ? sk.pal.fg : "#F6F5F4"
    }
}
