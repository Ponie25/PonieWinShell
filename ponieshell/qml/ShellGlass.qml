import QtQuick
import LiquidGlass

PanelGlass {
    id: glass
    // Keep local Shadow bindings intact when switching the theme back.
    Binding {
        target: glass
        property: "dark"
        when: Look.macMode
        value: !Look.macLight
    }
    liveGlass: Look.liveGlass
    liveSolid: Look.liveSolid
    nativeBlur: Window.window?.systemGlass ?? true
    on: Look.liquid
    opacity: Look.glassOpacity
    clearTint: Look.golden ? Look.glassTint : -1
    // Restore the original binding automatically on unload, fallback or
    // theme switch. A painted Rectangle beneath the shader blocks real
    // desktop transparency, even when the shader itself is translucent.
    property bool replaceBase: true
    Binding {
        target: glass.replaceBase ? glass.parent : null
        property: "color"
        value: "transparent"
        when: glass.replaceBase && glass.painted
    }
    backdropTone: Look.glassTone
    // Passive taps leave buttons, drags and Flickables in charge of input.
    // Only the native shader's touch uniforms change, never the backdrop.
    property bool interactive: !sourceOnly
    property point lastPress: Qt.point(width / 2, height / 2)
    contact: lastPress
    pressure: press.pressed ? 1 : 0
    Behavior on pressure {
        enabled: Look.motionEnabled
        NumberAnimation { duration: Look.motionDuration(160); easing.type: Easing.OutCubic }
    }
    TapHandler {
        id: press
        parent: glass.parent
        enabled: glass.active && glass.interactive && !glass.reduce
        gesturePolicy: TapHandler.DragThreshold
        onPressedChanged: if (pressed) glass.lastPress = point.position
    }
    wallpaper: Look.glassWall
    reduce: Look.reduceGlass
}
