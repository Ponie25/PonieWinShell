import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic

Rectangle {
    id: lens
    required property var modelTile
    readonly property var pal: modelTile.colors
    readonly property var info: modelTile.state
    readonly property string key: modelTile.placement.key
    readonly property bool narrow: modelTile.compact
    readonly property bool tall: modelTile.stacked
    readonly property bool radio: modelTile.control.more === true
    readonly property bool sound: key === "volume"
    // RustyMacOS 1b5ebe5: pops.rs draw_control and ui.rs control/badge.
    // Follow the same mode as the shell, even over a contrasting wallpaper.
    readonly property bool mac: Look.golden
    readonly property color ink: pal.fg
    readonly property color hover: mac ? Look.macHover : pal.track
    readonly property color disc: modelTile.on ? pal.primary : Look.macCard
    readonly property string title: key === "dnd" ? Tr.t("Focus") : key === "profile" ? Tr.t("Power")
        : sound ? Tr.t("Sound") : Look.golden && key === "output" ? Tr.t("Output") : modelTile.label
    readonly property string hint: info.label && info.label !== modelTile.label ? info.label : info.sub || ""
    readonly property string icon: key === "dnd" ? "nightlight" : info.icon || modelTile.control.icon
    readonly property string fallback: key === "dnd" ? "\uf186" : info.glyph || modelTile.control.glyph
    readonly property color activeInk: mac ? pal.inkPrimary : key === "record" ? "#ff3b30" : Look.systemBlue
    color: face.painted ? "transparent" : pal.glassSource ? pal.surface : pal.track
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: lens.sound || lens.radio
        onTapped: lens.modelTile.details()
    }
    radius: modelTile.glassRadius
    opacity: modelTile.unavailable ? 0.55 : 1
    ControlGlass { id: face; colors: lens.pal; controlTile: lens.mac; visible: !lens.modelTile.sample }
    Loader {
        anchors.fill: parent
        sourceComponent: lens.key === "media" ? playback : lens.modelTile.slider ? adjustment : toggle
    }
    component Label: Text {
        color: lens.ink
        font.family: Fonts.main
        font.pixelSize: lens.mac ? Math.round(12.5) : 12
        verticalAlignment: Text.AlignVCenter
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    Component {
        id: toggle
        Item {
            Controls.AbstractButton {
                id: row
                anchors.fill: parent
                scale: Look.glassSprings && down ? 0.94 : 1
                Behavior on scale { enabled: Look.glassSprings && Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.smooth } }
                text: lens.modelTile.label + (lens.hint ? " · " + lens.hint : "")
                Accessible.name: text
                hoverEnabled: true
                Controls.ToolTip.visible: hovered || visualFocus
                Controls.ToolTip.text: text
                Controls.ToolTip.delay: 500
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                onClicked: {
                    if (lens.radio && (!lens.narrow || lens.tall)) lens.modelTile.details()
                    else lens.modelTile.activated()
                }
                background: Rectangle {
                    radius: lens.radius
                    color: !lens.mac && lens.narrow && !lens.tall && lens.modelTile.on ? "white" :
                        row.hovered || row.down || row.visualFocus ? lens.hover : "transparent"
                    border.width: row.visualFocus ? 1 : 0
                    border.color: lens.pal.fg
                }
                contentItem: Item {}
            }
            GlassButton {
                id: emblem
                width: 36; height: width
                x: lens.narrow ? (parent.width - width) / 2 : lens.mac ? 14 : 13
                y: lens.tall ? (lens.mac ? 14 : 13) : (parent.height - height) / 2
                iconSize: lens.narrow ? 23 : 19
                solid: lens.mac
                symbol: lens.icon
                fallback: lens.fallback
                text: lens.modelTile.label + (lens.info.sub ? " · " + lens.info.sub : "")
                enabled: lens.radio && (!lens.narrow || lens.tall)
                selected: !lens.narrow || lens.tall || (lens.mac && lens.modelTile.on)
                highlight: lens.mac ? lens.disc : lens.modelTile.on ? "white" : lens.pal.track
                ink: lens.modelTile.on ? lens.activeInk : lens.ink
                onClicked: lens.modelTile.activated()
            }
            GlassButton {
                visible: lens.narrow && !lens.tall && lens.radio
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: 24; height: width
                symbol: "chevron_right"; fallback: "\uf054"
                iconSize: 12
                text: Tr.t("More…")
                highlight: lens.pal.track
                ink: lens.modelTile.on ? lens.pal.primary : lens.pal.fg
                onClicked: lens.modelTile.details()
            }
            Column {
                visible: !lens.narrow || lens.tall
                x: lens.narrow ? 4 : lens.tall ? (lens.mac ? 14 : 13) : lens.mac ? 56 : 55
                width: parent.width - x - (lens.narrow ? 4 : lens.mac ? 8 : 9)
                y: lens.tall ? parent.height - height - 16 : (parent.height - height) / 2
                Label {
                    width: parent.width
                    height: lens.mac ? 16.5 : implicitHeight
                    horizontalAlignment: lens.narrow ? Text.AlignHCenter : Text.AlignLeft
                    text: lens.title
                }
                Label {
                    visible: text !== ""
                    width: parent.width
                    height: lens.mac ? 16.5 : implicitHeight
                    horizontalAlignment: lens.narrow ? Text.AlignHCenter : Text.AlignLeft
                    color: lens.mac ? lens.pal.dim : lens.ink
                    text: lens.key === "dnd" || (Look.golden && lens.key === "output") ? "" : lens.hint
                    font.pixelSize: 11; font.weight: lens.mac ? Font.Medium : Font.Normal
                    fontSizeMode: lens.mac ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: 10
                }
            }
        }
    }
    Component {
        id: adjustment
        Item {
            id: gauge
            // RustyMacOS ui.rs slider: the visible track is 4 high. SLACK
            // extends its hit rectangle by 6 horizontally and 12 vertically.
            readonly property bool wide: lens.mac && lens.modelTile.placement.w === 4
            readonly property bool output: wide && lens.sound
            readonly property real mid: lens.mac ? Math.min(height - 14, 42) : 40
            readonly property real trackStart: wide ? (output ? 34 : 37) : low.x + low.width
            readonly property real trackEnd: wide ? width - (output ? 78 : 38) : high.x
            Label {
                x: 16; y: lens.mac ? 9.5 : 10
                width: parent.width - 32
                height: lens.mac ? 18 : implicitHeight
                text: lens.title
            }
            GlassButton {
                id: low
                x: gauge.wide ? (gauge.output ? 21 : 23.4) - width / 2 : 7
                y: gauge.mid - height / 2
                width: 32; height: width
                enabled: !!lens.info.canMute
                symbol: lens.key === "brightness" ? "brightness_low" : lens.sound && !lens.info.muted ? "volume_down" : lens.icon
                fallback: lens.fallback
                text: Tr.t(lens.info.muted ? "Unmute" : "Mute") + " · " + lens.title
                iconSize: 16; ink: lens.ink; highlight: lens.hover
                onClicked: lens.modelTile.activated()
            }
            Basic.Slider {
                id: level
                x: gauge.trackStart - padding
                width: Math.max(0, gauge.trackEnd - gauge.trackStart + 2 * padding)
                y: gauge.mid - height / 2
                height: lens.mac ? 28 : 32
                padding: lens.mac ? 6 : 0
                wheelEnabled: false
                hoverEnabled: true
                value: lens.info.level || 0
                Accessible.name: lens.title
                onMoved: lens.modelTile.levelChanged(value)
                Controls.ToolTip.visible: pressed || visualFocus
                Controls.ToolTip.text: Math.round(value * 100) + "%"
                handle: Item { width: 0; height: 0 }
                background: GlassRail {
                    x: level.leftPadding
                    width: level.availableWidth
                    trackHeight: lens.mac ? 4 : 4 * Look.sliderThick
                    showHandle: !lens.mac
                    position: level.visualPosition
                    engaged: level.hovered || level.pressed || level.visualFocus
                    muted: !!lens.info.muted
                    ink: lens.ink
                    track: lens.pal.track
                    trackInk: lens.mac ? Qt.alpha(lens.ink, 0.11) : track
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: lens.mac && level.visualFocus
                radius: lens.radius; color: "transparent"
                border.width: 1; border.color: lens.pal.primary
            }
            GlassButton {
                id: high
                x: gauge.wide ? parent.width - (gauge.output ? 61 : 24.5) - width / 2 : parent.width - 7 - width
                width: visible ? 32 : 9; height: width
                y: gauge.mid - height / 2
                visible: lens.sound || lens.key === "brightness" || (gauge.wide && lens.key === "mic")
                enabled: lens.sound
                symbol: lens.sound ? "volume_up" : lens.key === "mic" ? "mic" : "brightness_high"
                fallback: lens.fallback
                iconSize: 16; ink: lens.ink; highlight: lens.hover
                text: Tr.t("Audio output")
                onClicked: lens.modelTile.details()
            }
            GlassButton {
                visible: gauge.output
                x: parent.width - 40; y: gauge.mid - 13
                width: 26; height: 26
                selected: true
                highlight: Look.macCard
                symbol: "speaker"; fallback: String.fromCodePoint(0xF04C3)
                iconSize: 16; ink: lens.ink
                text: Tr.t("Audio output")
                onClicked: lens.modelTile.details()
            }
        }
    }
    Component {
        id: playback
        Item {
            id: player
            readonly property bool square: lens.mac && lens.tall
            readonly property string artist: square && Player.has ? Player.artist : ""
            readonly property real titleY: artist ? 62 : 71.5
            Rectangle {
                id: cover
                x: player.square ? 14 : 13; y: lens.tall ? x : (parent.height - height) / 2
                width: player.square ? 40 : 38; height: width
                radius: player.square ? 9 : 8
                color: lens.hover
                ShapeImage {
                    anchors.fill: parent
                    source: Player.art; kind: "square"
                    visible: source !== ""
                }
                MIcon { anchors.centerIn: parent; visible: !lens.mac && !Player.art; size: 21; name: "music_note"; glyph: "\uf001"; color: lens.pal.fg }
            }
            GlassButton {
                visible: lens.mac && lens.tall && !lens.modelTile.sample
                anchors.right: parent.right; anchors.rightMargin: 14
                y: cover.y; width: 36; height: width
                highlight: lens.hover
                symbol: "airplay"; fallback: "\uf028"
                iconSize: 17; ink: lens.ink
                text: Tr.t("Audio output")
                onClicked: lens.modelTile.details()
            }
            Label {
                x: lens.tall ? cover.x : cover.x + cover.width + 9
                y: player.square ? player.titleY : lens.tall ? parent.height - 66 : (parent.height - height) / 2
                height: player.square ? 16 : undefined
                width: parent.width - x - (player.square ? 14 : 10) - (lens.tall ? 0 : transport.width)
                text: Player.has ? Player.title : Tr.t("Not Playing")
            }
            Label {
                visible: !!player.artist
                x: cover.x; y: player.titleY + 16.5
                width: parent.width - 28; height: 16
                font.pixelSize: 11; font.weight: Font.Medium
                color: lens.pal.dim
                text: player.artist
            }
            Row {
                id: transport
                width: player.square ? 113.6 : lens.tall ? parent.width - 18 : 108
                x: player.square ? (parent.width - width) / 2 : parent.width - width - 9
                y: player.square ? 95 : parent.height - height - (lens.tall ? 8 : 13)
                spacing: player.square ? 8.8 : 0
                Repeater {
                    model: [
                        [lens.mac ? "fast_rewind" : "skip_previous", "\uf048", Tr.t("Previous"), Player.p?.canGoPrevious],
                        [Player.playing ? "pause" : "play_arrow", Player.playing ? "\uf04c" : "\uf04b", Tr.t(Player.playing ? "Pause" : "Play"), Player.p?.canTogglePlaying],
                        [lens.mac ? "fast_forward" : "skip_next", "\uf051", Tr.t("Next"), Player.p?.canGoNext]
                    ]
                    delegate: GlassButton {
                        required property var modelData
                        required property int index
                        width: player.square ? 32 : transport.width / 3; height: player.square ? 32 : 36
                        symbol: modelData[0]; fallback: modelData[1]
                        text: modelData[2]
                        enabled: !!modelData[3]
                        opacity: lens.mac ? (Player.has ? 1 : index === 1 ? 0.55 : 0.26) : enabled ? 1 : 0.55
                        solid: lens.mac
                        iconSize: index === 1 ? 25 : 19
                        ink: lens.ink; highlight: lens.hover
                        onClicked: index === 0 ? Player.prev() : index === 1 ? Player.toggle() : Player.next()
                    }
                }
            }
        }
    }
}
