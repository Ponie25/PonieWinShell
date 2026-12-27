import QtQuick
import "ControlCenterLayout.js" as Layout
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

Item {
    id: tile
    required property var placement
    required property var control
    required property var state
    required property var colors
    property bool editing: false
    property bool selected: false
    property bool dropPreview: false
    property bool sample: false
    property Component mediaComponent
    signal activated()
    signal details()
    signal levelChanged(real value)

    readonly property bool glass: Look.liquid && (!sample || width >= Layout.cell(Look.golden)) && !(slider && compact)
        && !(control.kind === "media" && placement.w === 4 && stacked && Player.has && !sample)
    readonly property bool compact: placement.w === 1
    readonly property bool stacked: placement.h === 2
    readonly property bool tallCompact: compact && stacked
    readonly property bool slider: control.kind === "slider" && (!compact || stacked)
    readonly property bool compactSlider: control.kind === "slider" && !slider
    readonly property bool unavailable: state.available === false
    readonly property bool on: state.on === true || (compactSlider && state.muted === true)
    readonly property string label: Tr.t(control.label)
    readonly property string title: compact && !stacked ? (state.compactLabel || label) : (state.label || label)
    readonly property string displayTitle: title === label && control.short && width < (compact ? 87 : 176) ? Tr.t(control.short) : title
    readonly property color ink: on ? colors.inkPrimary : colors.fg
    readonly property color dim: on ? colors.inkPrimary : colors.dim
    readonly property real corner: Look.sq ? 0 : (compact && !stacked ? (on ? 22 : height / 2) : 24)
    // Use the same silhouette for the tile and the edit focus ring.
    readonly property real glassRadius: slider ? (Look.golden ? 25 : 24)
        : Look.golden && control.kind === "media" && stacked ? 32.9
        : Math.min(Look.golden ? 32 : 31, width / 2, height / 2)
    readonly property bool shortEditTile: height < 58
    readonly property rect removeRect: Qt.rect(slider ? width - 22 : 0, 0, 22, 22)
    readonly property rect resizeRect: Qt.rect(width - 28 - (glass && slider && shortEditTile ? removeRect.width : 0),
        shortEditTile ? (height - 24) / 2 : height - 28, 24, 24)

    Rectangle {
        anchors.fill: parent
        visible: !tile.glass && !tile.slider && (!media.active || tile.placement.w < 4 || !tile.stacked)
        radius: tile.corner
        color: tile.on ? tile.colors.primary : (body.hovered || body.visualFocus ? tile.colors.cardHi : tile.colors.card)
        Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutCubic } }
    }
    Controls.AbstractButton {
        id: body
        anchors.fill: parent
        enabled: !tile.editing && !tile.unavailable
        visible: !tile.glass && !tile.slider && !media.active
        hoverEnabled: true
        text: tile.title
        Accessible.name: tile.compactSlider ? Tr.t(tile.state.muted ? "Unmute" : "Mute") + " · " + text : text
        Controls.ToolTip.visible: hovered && (nameText.truncated || tile.displayTitle !== tile.title || tile.compactSlider)
        Controls.ToolTip.text: Accessible.name
        Controls.ToolTip.delay: 600
        onClicked: {
            Sfx.play(tile.control.kind === "output" || tile.compactSlider ? "click" : (tile.on ? "switch-off" : "switch-on"))
            tile.activated()
        }
        background: null
        contentItem: Item {}
    }
    Item {
        anchors.fill: parent
        visible: body.visible
        opacity: tile.unavailable ? 0.55 : 1
        MIcon {
            id: controlIcon
            x: tile.compact ? (parent.width - width) / 2 : 18
            y: tile.stacked ? 16 : (tile.compact ? Math.round((parent.height - 42) / 2) : (parent.height - height) / 2)
            name: tile.state.icon || tile.control.icon
            glyph: tile.state.glyph || tile.control.glyph
            color: tile.ink; size: tile.stacked ? 27 : 20
        }
        Column {
            x: tile.compact ? 4 : (tile.stacked ? 16 : 52)
            y: tile.stacked ? parent.height - height - 14 : (tile.compact ? controlIcon.y + 25 : (parent.height - height) / 2)
            width: parent.width - x - (tile.compact ? 4 : moreButton.visible && !tile.stacked ? 37 : 12)
            spacing: 2
            Text {
                visible: tile.stacked && tile.title !== tile.label
                width: parent.width; elide: Text.ElideRight
                horizontalAlignment: tile.tallCompact ? Text.AlignHCenter : Text.AlignLeft
                text: tile.label; color: tile.dim
                font.family: Fonts.main; font.pixelSize: 11
            }
            Text {
                id: nameText
                width: parent.width; elide: Text.ElideRight
                horizontalAlignment: tile.compact ? Text.AlignHCenter : Text.AlignLeft
                text: tile.displayTitle; color: tile.ink
                font.family: Fonts.main; font.pixelSize: tile.compact ? (tile.stacked ? 12 : 11) : (tile.stacked ? 15 : 13)
                font.weight: tile.compact ? Font.Medium : Font.DemiBold
            }
            Text {
                visible: (!tile.compact || tile.stacked) && text !== ""
                width: parent.width; elide: Text.ElideRight
                horizontalAlignment: tile.tallCompact ? Text.AlignHCenter : Text.AlignLeft
                text: tile.state.sub || ""; color: tile.dim
                font.family: Fonts.main; font.pixelSize: 11
            }
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 10
            y: 8
            visible: tile.compactSlider
            text: Math.round((tile.state.level || 0) * 100) + "%"
            color: tile.dim; font.family: Fonts.numbers; font.pixelSize: 9
        }
        Controls.AbstractButton {
            id: moreButton
            anchors.right: parent.right
            anchors.rightMargin: tile.stacked ? 8 : 0
            y: tile.compact ? 4 : (tile.stacked ? 10 : (parent.height - height) / 2)
            width: tile.compact ? 24 : 39; height: tile.stacked ? 36 : 30
            visible: tile.control.more === true || tile.control.kind === "output"
            opacity: tile.editing ? 0 : 1
            enabled: !tile.editing && !tile.unavailable
            hoverEnabled: true
            text: tile.title
            Accessible.name: Tr.t("More options") + " · " + tile.title
            onClicked: {
                Sfx.play("click")
                if (tile.control.kind === "output") tile.activated()
                else tile.details()
            }
            background: Rectangle {
                radius: Look.sq ? 0 : 12
                color: moreButton.hovered || moreButton.visualFocus ? tile.colors.track : "transparent"
            }
            contentItem: MIcon {
                name: tile.control.kind === "output" ? "expand_more" : "chevron_right"
                glyph: tile.control.kind === "output" ? "󰅀" : ""
                color: tile.ink; size: 16
            }
        }
    }

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: parent.width
        height: tile.stacked ? parent.height : Math.min(parent.height, 46)
        visible: !tile.glass && tile.slider
        clip: true
        radius: Look.sq ? 0 : Math.min(width, height) / 2
        color: tile.colors.card
        opacity: tile.unavailable ? 0.5 : 1
        Rectangle {
            anchors.left: parent.left; anchors.bottom: parent.bottom
            width: tile.stacked ? parent.width : Math.max(46, parent.width * level.position)
            height: tile.stacked ? Math.max(40, parent.height * level.position) : parent.height
            radius: parent.radius
            color: tile.state.muted ? tile.colors.cardHi : tile.colors.primary
            Behavior on width { enabled: Look.motionEnabled && !level.pressed; NumberAnimation { duration: Look.motionDuration(130) } }
            Behavior on height { enabled: Look.motionEnabled && !level.pressed; NumberAnimation { duration: Look.motionDuration(130) } }
        }
        Basic.Slider {
            id: level
            x: tile.stacked ? 0 : 46
            y: 0
            width: tile.stacked ? parent.width : parent.width - 46
            height: tile.stacked ? parent.height - 40 : parent.height
            orientation: tile.stacked ? Qt.Vertical : Qt.Horizontal
            padding: 0
            wheelEnabled: false
            enabled: !tile.editing && !tile.unavailable
            value: tile.state.level || 0
            Accessible.name: tile.label
            onMoved: tile.levelChanged(value)
            background: Rectangle {
                color: "transparent"
                radius: pill.radius
                border.width: level.visualFocus ? 1 : 0; border.color: tile.colors.fg
            }
            handle: Item { width: 0; height: 0 }
        }
        Item {
            anchors.left: parent.left; anchors.bottom: parent.bottom
            width: tile.stacked ? parent.width : 46
            height: tile.stacked ? 40 : parent.height
            MIcon {
                anchors.centerIn: parent
                name: tile.state.icon || tile.control.icon
                glyph: tile.state.glyph || tile.control.glyph
                color: tile.state.muted ? tile.colors.dim : tile.colors.inkPrimary
                size: 19
            }
            Controls.AbstractButton {
                anchors.fill: parent
                visible: tile.state.canMute === true
                enabled: !tile.editing && !tile.unavailable
                hoverEnabled: true
                text: tile.state.muted ? Tr.t("Unmute") : Tr.t("Mute")
                Accessible.name: text + " · " + tile.label
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: text
                Controls.ToolTip.delay: 550
                onClicked: { Sfx.play("click"); tile.activated() }
                background: null
                contentItem: Item {}
            }
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            enabled: tile.placement.key === "volume" && !tile.editing
            onTapped: tile.details()
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 13
            visible: tile.stacked
            text: Math.round(level.value * 100) + "%"
            color: !tile.state.muted && level.value >= 0.85 ? tile.colors.inkPrimary : tile.colors.fg
            font.family: Fonts.numbers; font.pixelSize: 11
        }
    }

    Loader {
        anchors.fill: parent
        active: tile.visible && tile.glass
        enabled: !tile.editing && !tile.unavailable
        sourceComponent: GlassTile { modelTile: tile }
    }
    Loader {
        id: media
        anchors.fill: parent
        anchors.margins: tile.control.kind === "media" && (tile.placement.w === 2 || !tile.stacked) ? 10 : 0
        active: !tile.glass && tile.visible && tile.control.kind === "media" && Player.has && !tile.sample
        enabled: !tile.editing
        sourceComponent: tile.stacked && tile.placement.w === 4 ? tile.mediaComponent : compactPlayer
    }
    Component {
        id: compactPlayer
        AudioPlayer { pal: tile.colors; dense: !tile.stacked; stacked: tile.stacked }
    }

    Rectangle {
        anchors.fill: parent
        visible: tile.editing && (tile.selected || tile.dropPreview)
        color: "transparent"
        border.width: tile.dropPreview ? 2 : 1
        border.color: tile.on && !tile.glass ? Qt.rgba(tile.ink.r, tile.ink.g, tile.ink.b, 0.6) : tile.colors.primary
        radius: tile.glass ? tile.glassRadius : tile.slider ? (Look.sq ? 0 : Math.min(pill.width, pill.height) / 2) : tile.corner
    }
    Rectangle {
        visible: Look.liquid && !tile.sample && opacity > 0
        opacity: tile.editing ? 1 : 0
        Behavior on opacity {
            enabled: Look.motionEnabled
            NumberAnimation { duration: Look.motionDuration(180); easing.type: Easing.InOutQuad }
        }
        x: tile.removeRect.x + 2; y: tile.removeRect.y + 2
        width: tile.removeRect.width - 4; height: width; radius: width / 2
        color: tile.colors.fg
        border.width: 1; border.color: tile.colors.track
        Rectangle { anchors.centerIn: parent; width: 9; height: 2; radius: 1; color: Look.macMode ? Look.macSurface : tile.colors.cardBase }
    }
    Item {
        id: resizeMark
        visible: tile.editing && tile.selected && tile.control.sizes.length > 1
        x: tile.resizeRect.x + 8; y: tile.resizeRect.y + 8
        width: 8; height: 8
        readonly property bool onFill: tile.slider && !tile.state.muted
            && (tile.stacked || tile.state.level > x / tile.width)
        readonly property color ink: tile.glass ? tile.colors.dim : onFill ? tile.colors.inkPrimary : tile.dim
        Rectangle { anchors.right: parent.right; width: 2; height: parent.height; radius: 1; color: resizeMark.ink }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; radius: 1; color: resizeMark.ink }
    }
}
