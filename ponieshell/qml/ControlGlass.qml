import QtQuick
import QtQuick.Effects
import "ControlCenterLayout.js" as Layout

// Only free-standing controls receive a lens. Controls inside another sheet
// use its material, with a translucent fill for interaction or selection.
Item {
    id: plate
    required property var colors
    property bool controlTile: Look.golden && colors.floatingGlass === true
    readonly property bool floating: !!colors.glassSource || (Look.golden && colors.floatingGlass === true)
    readonly property bool painted: glass.painted
    anchors.fill: parent
    visible: Look.liquid
    // Free-standing tiles have no backing panel. Follow Shadow.qml's
    // geometry, with a continuous falloff at the clear edges.
    RectangularShadow {
        anchors.fill: parent
        visible: Look.golden && !glass.liveActive && !Look.reduceGlass && Look.shadows && Look.shadowPanels &&
                 Look.shadowSize > 0 && plate.floating && plate.painted
        radius: plate.parent.radius
        blur: Math.min(Look.shadowSize, Layout.gap(Look.golden))
        // Make::Tile has no drop. Bound the blur to the gutter so the
        // scrolling viewport never clips a large outer rectangle.
        offset: Qt.vector2d(0, 0)
        color: Qt.rgba(0, 0, 0, Look.shadowStrength * 0.098)
        opacity: glass.opacity
    }
    ShellGlass {
        id: glass
        on: plate.visible && plate.floating
        materialRole: plate.controlTile && !reduce ? "control" : "tile"
        scene: plate.colors.glassSource ?? null
        corner: plate.parent.radius
        dark: !plate.colors.light
        lensColor: plate.colors.lensColor ?? null
        replaceBase: false
        opacity: plate.colors.a ?? Look.glassOpacity
    }
}
