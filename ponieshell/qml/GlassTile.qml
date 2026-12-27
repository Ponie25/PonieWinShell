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
    // Use the existing Windows state and placement, with the appearance of
    // the supplied iPhone controls. A Focus tile keeps its own badge.
    readonly property bool phone: Look.golden
    readonly property bool selected: phone && modelTile.on && !modelTile.slider && key !== "dnd"
    readonly property color paper: phone && pal.light ? "white" : "#f9f9f9"
    readonly property color ink: selected ? "black" : phone && !pal.light ? "white" : pal.fg
    readonly property color secondary: selected ? "#88888c" : phone ? Qt.alpha(ink, 0.5) : ink
    readonly property string title: key === "dnd" ? Tr.t("Focus") : key === "profile" ? Tr.t("Power")
        : sound ? Tr.t("Sound") : Look.golden && key === "output" ? Tr.t("Output") : modelTile.label
    readonly property string hint: info.label && info.label !== modelTile.label ? info.label : info.sub || ""
    readonly property string icon: key === "dnd" ? "nightlight" : info.icon || modelTile.control.icon
    readonly property string fallback: key === "dnd" ? "\uf186" : info.glyph || modelTile.control.glyph
    readonly property color activeInk: phone ? (key === "record" || key === "muteMic" ? "#ef6968" : "#6cadff")
        : key === "record" ? "#ff3b30" : Look.systemBlue
    color: face.painted ? "transparent" : pal.glassSource ? pal.surface : pal.track
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: lens.sound || lens.radio
        onTapped: lens.modelTile.details()
    }
    radius: !phone && modelTile.slider ? 24 : Math.min(31, width / 2, height / 2)
    opacity: modelTile.unavailable ? 0.55 : 1
    ControlGlass { id: face; colors: lens.pal; controlTile: lens.phone; visible: !lens.modelTile.sample }
    Loader {
        anchors.fill: parent
        sourceComponent: lens.key === "media" ? playback : lens.modelTile.slider ? adjustment : toggle
    }
    component Label: Text {
        color: lens.ink
        font.family: Fonts.main
        font.pixelSize: 12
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
                    color: lens.selected ? lens.paper :
                        !lens.phone && lens.narrow && !lens.tall && lens.modelTile.on ? "white" :
                        row.hovered || row.down || row.visualFocus ? lens.pal.track : "transparent"
                    border.width: row.visualFocus ? 1 : 0
                    border.color: lens.pal.fg
                }
                contentItem: Item {}
            }
            GlassButton {
                id: emblem
                width: 36; height: width
                x: lens.narrow ? (parent.width - width) / 2 : 13
                y: lens.tall ? 13 : (parent.height - height) / 2
                iconSize: lens.phone ? (lens.narrow ? 32 : lens.radio ? 26 : 23) : lens.narrow ? 23 : 19
                solid: lens.phone
                symbol: lens.icon
                fallback: lens.fallback
                text: lens.modelTile.label + (lens.info.sub ? " · " + lens.info.sub : "")
                enabled: lens.radio && (!lens.narrow || lens.tall)
                selected: lens.phone ? lens.key === "dnd" && !lens.narrow : !lens.narrow || lens.tall
                highlight: lens.phone && selected ? lens.paper : lens.modelTile.on && !lens.phone ? "white" : lens.pal.track
                ink: lens.phone && selected ? (lens.modelTile.on ? lens.activeInk : "#bababd")
                    : lens.modelTile.on ? lens.activeInk : lens.ink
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
                ink: lens.modelTile.on ? lens.activeInk : lens.pal.fg
                onClicked: lens.modelTile.details()
            }
            Column {
                visible: !lens.narrow || lens.tall
                x: lens.narrow ? 4 : lens.tall ? 13 : lens.phone ? 56 : 55
                width: parent.width - x - (lens.narrow ? 4 : 9)
                y: lens.tall ? parent.height - height - 16 : (parent.height - height) / 2
                Label {
                    width: parent.width
                    horizontalAlignment: lens.narrow ? Text.AlignHCenter : Text.AlignLeft
                    text: lens.title
                }
                Label {
                    visible: text !== ""
                    width: parent.width
                    horizontalAlignment: lens.narrow ? Text.AlignHCenter : Text.AlignLeft
                    text: lens.key === "dnd" || (Look.golden && lens.key === "output") ? "" : lens.hint
                    font.pixelSize: 11; font.weight: Font.Normal
                    color: lens.secondary
                    fontSizeMode: lens.phone ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: 10
                }
            }
        }
    }
    Component {
        id: adjustment
        Item {
            id: gauge
            readonly property color accent: lens.info.muted ? "#ef6968"
                : lens.key === "brightness" ? "#f8cf45" : "#56c0e4"
            // Keep horizontal hit targets. Clip a full capsule at the level
            // so the moving edge is straight, even near 0% or 100%.
            Item {
                visible: lens.phone
                clip: true
                width: parent.width * level.position
                x: level.mirrored ? parent.width - width : 0
                height: parent.height
                Rectangle {
                    x: -parent.x
                    width: gauge.width; height: gauge.height
                    radius: lens.radius; color: lens.paper
                }
            }
            Label {
                visible: !lens.phone
                x: 16; y: 10
                width: parent.width - 32
                text: lens.title
            }
            GlassButton {
                id: low
                x: lens.phone ? (parent.height < 44 ? 4 : 9) : 7
                y: lens.phone ? (parent.height - height) / 2 : 24
                width: lens.phone ? Math.min(44, parent.height) : 32; height: width
                solid: lens.phone
                z: lens.phone ? 1 : 0
                enabled: !!lens.info.canMute
                symbol: lens.phone ? lens.icon : lens.key === "brightness" ? "brightness_low" : lens.sound && !lens.info.muted ? "volume_down" : lens.icon
                fallback: lens.fallback
                text: Tr.t(lens.info.muted ? "Unmute" : "Mute") + " · " + lens.title
                iconSize: lens.phone ? (parent.height < 44 ? 19 : 32) : 16
                readonly property real center: (x + width / 2) / gauge.width
                ink: lens.phone && level.position >= (level.mirrored ? 1 - center : center) ? gauge.accent : lens.pal.fg
                highlight: lens.pal.track
                onClicked: lens.modelTile.activated()
            }
            Basic.Slider {
                id: level
                anchors.left: lens.phone ? parent.left : low.right
                anchors.right: lens.phone ? parent.right : high.left
                anchors.verticalCenter: low.verticalCenter
                height: lens.phone ? parent.height : 32
                padding: 0
                wheelEnabled: false
                hoverEnabled: true
                value: lens.info.level || 0
                Accessible.name: lens.title
                onMoved: lens.modelTile.levelChanged(value)
                Controls.ToolTip.visible: pressed || visualFocus
                Controls.ToolTip.text: Math.round(value * 100) + "%"
                handle: Item { width: 0; height: 0 }
                background: GlassRail {
                    visible: !lens.phone
                    position: level.visualPosition
                    engaged: level.hovered || level.pressed || level.visualFocus
                    muted: !!lens.info.muted
                    ink: lens.pal.fg
                    track: lens.pal.track
                }
            }
            Rectangle {
                anchors.fill: parent
                visible: lens.phone && level.visualFocus
                radius: lens.radius; color: "transparent"
                border.width: 1; border.color: Look.systemBlue
            }
            GlassButton {
                id: high
                anchors.right: parent.right; anchors.rightMargin: 7
                width: visible ? 32 : 9; height: width
                y: low.y
                visible: !lens.phone && (lens.sound || lens.key === "brightness")
                enabled: lens.sound
                symbol: lens.sound ? "volume_up" : "brightness_high"
                fallback: lens.fallback
                iconSize: 16; ink: lens.pal.fg; highlight: lens.pal.track
                text: Tr.t("Audio output")
                onClicked: lens.modelTile.details()
            }
        }
    }
    Component {
        id: playback
        Item {
            Rectangle {
                id: cover
                x: 13; y: lens.tall ? 13 : (parent.height - height) / 2
                width: lens.phone && lens.tall ? 46 : 38; height: width
                radius: lens.phone ? 12 : 8
                color: !lens.phone ? lens.pal.track : Qt.alpha(lens.paper, lens.pal.light ? 0.5 : 0.10)
                ShapeImage {
                    anchors.fill: parent
                    source: Player.art; kind: "square"
                    visible: source !== ""
                }
                MIcon { anchors.centerIn: parent; visible: !lens.phone && !Player.art; size: 21; name: "music_note"; glyph: "\uf001"; color: lens.pal.fg }
            }
            GlassButton {
                visible: lens.phone && lens.tall && !lens.modelTile.sample
                anchors.right: parent.right; anchors.rightMargin: 13
                y: cover.y; width: 36; height: width
                selected: true
                highlight: lens.pal.light ? Qt.alpha(lens.paper, 0.5) : lens.pal.track
                symbol: "airplay"; fallback: "\uf028"
                iconSize: 17; ink: lens.ink
                text: Tr.t("Audio output")
                onClicked: lens.modelTile.details()
            }
            Label {
                x: lens.tall ? cover.x : cover.x + cover.width + 9
                font.pixelSize: lens.phone && lens.tall ? 13 : 12
                y: lens.tall ? (lens.phone ? parent.height * 0.59 - height / 2 : parent.height - 66) : (parent.height - height) / 2
                width: parent.width - x - 10 - (lens.tall ? 0 : transport.width)
                text: Player.has ? Player.title : Tr.t("Not Playing")
            }
            Row {
                id: transport
                width: lens.tall ? parent.width - 18 : 108
                x: parent.width - width - 9
                y: parent.height - height - (lens.tall ? (lens.phone ? 4 : 8) : 13)
                Repeater {
                    model: [
                        [lens.phone ? "fast_rewind" : "skip_previous", "\uf048", Tr.t("Previous"), Player.p?.canGoPrevious],
                        [Player.playing ? "pause" : "play_arrow", Player.playing ? "\uf04c" : "\uf04b", Tr.t(Player.playing ? "Pause" : "Play"), Player.p?.canTogglePlaying],
                        [lens.phone ? "fast_forward" : "skip_next", "\uf051", Tr.t("Next"), Player.p?.canGoNext]
                    ]
                    delegate: GlassButton {
                        required property var modelData
                        required property int index
                        width: transport.width / 3; height: 36
                        symbol: modelData[0]; fallback: modelData[1]
                        text: modelData[2]
                        enabled: !!modelData[3]
                        opacity: enabled ? 1 : lens.phone ? (index === 1 ? 1 : 0.28) : 0.55
                        solid: lens.phone
                        iconSize: lens.phone ? (index === 1 ? 30 : 23) : index === 1 ? 25 : 19
                        ink: lens.pal.fg; highlight: lens.pal.track
                        onClicked: index === 0 ? Player.prev() : index === 1 ? Player.toggle() : Player.next()
                    }
                }
            }
        }
    }
}
