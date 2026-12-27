import QtQuick
import QtQuick.Controls as Controls

Controls.AbstractButton {
    id: button
    required property string symbol
    required property string fallback
    required property color ink
    required property color highlight
    property int iconSize: 19
    property bool solid: false
    property bool selected: false
    Accessible.name: text
    hoverEnabled: true
    scale: Look.glassSprings && down ? 0.9 : 1
    Behavior on scale {
        enabled: Look.motionEnabled && Look.glassSprings
        NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.smooth }
    }
    Controls.ToolTip.visible: hovered || visualFocus
    Controls.ToolTip.text: text
    Controls.ToolTip.delay: 450
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: height / 2
        color: button.selected || button.hovered || button.down || button.visualFocus ? button.highlight : "transparent"
        border.width: button.visualFocus ? 1 : 0
        border.color: button.ink
    }
    contentItem: MIcon {
        size: button.iconSize
        font.variableAxes: button.solid && DashFont.symbols ? ({ "FILL": 1 }) : ({})
        renderType: button.solid ? Text.CurveRendering : Text.QtRendering
        name: button.symbol
        glyph: button.fallback
        color: button.ink
    }
}
