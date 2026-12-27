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
        visible: Look.golden && !Look.reduceGlass && Look.shadows && Look.shadowPanels &&
                 Look.shadowSize > 0 && plate.floating && plate.painted
        radius: plate.parent.radius
        blur: Math.min(Look.shadowSize, Layout.glassGap)
        offset: Qt.vector2d(0, Math.round(blur * 0.25))
        // Shadow.qml's blur cap prevents the shadow showing through pale glass.
        readonly property real strength: Look.shadowStrength * 0.16
        readonly property real amp: plate.controlTile && plate.colors.light && height > Layout.audioHeight
            ? Math.min(strength, 0.026) : strength
        color: Qt.rgba(0, 0, 0, amp * (6 - 0.8 * 3.5))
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
