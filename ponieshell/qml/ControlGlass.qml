import QtQuick

// Only free-standing controls receive a lens. Controls inside another sheet
// use its material, with a translucent fill for interaction or selection.
Item {
    id: plate
    required property var colors
    readonly property bool floating: !!colors.glassSource || (Look.golden && colors.floatingGlass === true)
    readonly property bool painted: glass.painted
    anchors.fill: parent
    visible: Look.liquid
    ShellGlass {
        id: glass
        on: plate.visible && plate.floating
        materialRole: "tile"
        scene: plate.colors.glassSource ?? null
        corner: plate.parent.radius
        dark: !plate.colors.light
        replaceBase: false
        opacity: plate.colors.a ?? Look.glassOpacity
    }
}
