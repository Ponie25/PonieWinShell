import QtQuick

// The background of a desktop widget; its colors come from the widget's palette (WPal.qml).
//   DarkShadow: frosted glass over your blurred wallpaper (or a plain dark card, or solid when blur is off / Light mode)
//   Google:     a soft card tinted with your theme color, rounder corners
//   Outline:    no fill, only a thin line; the text sits right on the wallpaper
Rectangle {
    property real k: 1     // 0 = no background, 1 = normal
    property var pal: null
    readonly property bool glass: Look.blur && !Look.flat
    radius: Look.sq ? 0 : (pal ? pal.radius : 26)
    // tell the widget's window about this card (niri blurs behind the cards only)
    property var holderItem: null
    Component.onCompleted: {
        for (let p = parent; p; p = p.parent) if (p.widgetHolder === true) { holderItem = p; p.cards = p.cards.concat([this]); break }
    }
    Component.onDestruction: if (holderItem) { const me = this; holderItem.cards = holderItem.cards.filter(c => c !== me) }
    // k may already include the editor's global opacity (shaped widgets).
    readonly property real strengthK: Look.macMode && Number.isFinite(pal?.k) ? Math.min(k, pal.k) : k
    readonly property real lensOpacity: strengthK * Look.glassOpacity
    color: widgetGlass.painted ? "transparent" : Look.macMode && pal && pal.theme !== "outline"
        ? (strengthK > 0.02 ? pal.goldenFill : "transparent") : fallbackColor
    readonly property color fallbackColor: pal ? pal.cardColor : Qt.rgba(0.10, 0.10, 0.115, 0.46 * k)
    border.width: Look.macMode && pal?.theme === "outline" && strengthK > 0.02 ? pal.edgeWidth
                  : Look.liquid ? 0 : pal ? pal.edgeWidth : 1
    border.color: pal ? pal.edge : Qt.rgba(1, 1, 1, 0.10 * k)
    ShellGlass {
        id: widgetGlass
        replaceBase: false
        on: Look.liquid && Look.blur && parent.strengthK > 0.02 && parent.fallbackColor.a > 0 &&
            (!Look.golden || (parent.lensOpacity > 0 && parent.pal?.theme !== "outline"))
        materialRole: Look.golden ? "control" : "regular"
        dark: !parent.pal?.light
        opacity: parent.lensOpacity
    }
    Frame { opacity: parent.k > 0.02 ? 1 : 0 }      // V4.98 Minimal mode
    // a soft shadow under the card (Settings > Desktop > Windows > Shell shadows)
    Shadow {
        z: -1; anchors.fill: parent; radius: Look.sq ? 0 : parent.radius
        on: Look.shadows && Look.shadowWidgets && parent.strengthK > 0.02 && parent.fallbackColor.a > 0.05 &&
            (!Look.macMode || (Look.golden && parent.lensOpacity > 0 && !Look.reduceGlass))
        size: Look.shadowSize * 0.8
        strength: Look.shadowStrength * (Look.golden ? 0.16 * parent.lensOpacity : 0.8)
    }
    // a soft light along the top edge of the glass
    Rectangle {
        visible: !Look.liquid && (pal ? pal.shine : parent.glass) && parent.k > 0.02
        anchors.fill: parent
        radius: Look.sq ? 0 : (parent.radius)
        opacity: 0.6 * parent.k
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.07) }
            GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.0) }
        }
    }
}
