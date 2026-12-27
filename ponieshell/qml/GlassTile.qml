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
    readonly property string title: key === "dnd" ? Tr.t("Focus") : key === "profile" ? Tr.t("Power")
        : sound ? Tr.t("Sound") : Look.golden && key === "output" ? Tr.t("Output") : modelTile.label
    readonly property string hint: info.label && info.label !== modelTile.label ? info.label : info.sub || ""
    readonly property string icon: key === "dnd" ? "nightlight" : info.icon || modelTile.control.icon
    readonly property string fallback: key === "dnd" ? "\uf186" : info.glyph || modelTile.control.glyph
    readonly property color activeInk: key === "record" ? "#ff3b30" : Look.systemBlue
    color: face.painted ? "transparent" : pal.glassSource ? pal.surface : pal.track
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: lens.sound || lens.radio
        onTapped: lens.modelTile.details()
    }
    radius: Look.golden ? (!tall && !modelTile.slider ? height / 2 : Math.min(26, width / 2, height / 2))
        : modelTile.slider ? 24 : Math.min(31, width / 2, height / 2)
    opacity: modelTile.unavailable ? 0.55 : 1
    ControlGlass { id: face; colors: lens.pal; visible: !lens.modelTile.sample }
    Loader {
        anchors.fill: parent
        sourceComponent: lens.key === "media" ? playback : lens.modelTile.slider ? adjustment : toggle
    }
    component Label: Text {
        color: lens.pal.fg
        font.family: Fonts.main
        font.pixelSize: 12
        font.weight: Font.DemiBold
        style: Look.golden && !lens.pal.light ? Text.Raised : Text.Normal
        styleColor: lens.pal.cardBase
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
                    color: lens.narrow && !lens.tall && lens.modelTile.on ? "white" :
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
                iconSize: lens.narrow ? 23 : 19
                symbol: lens.icon
                fallback: lens.fallback
                text: lens.modelTile.label + (lens.info.sub ? " · " + lens.info.sub : "")
                enabled: lens.radio && (!lens.narrow || lens.tall)
                selected: !lens.narrow || lens.tall
                highlight: lens.modelTile.on ? "white" : lens.pal.track
                ink: lens.modelTile.on ? lens.activeInk : lens.pal.fg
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
                x: lens.narrow ? 4 : lens.tall ? 13 : 55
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
                    color: lens.pal.fg
                }
            }
        }
    }
    Component {
        id: adjustment
        Item {
            Label {
                x: 16; y: 10
                width: parent.width - 32
                text: lens.title
            }
            GlassButton {
                id: low
                x: 7; y: 24; width: 32; height: width
                enabled: !!lens.info.canMute
                symbol: lens.key === "brightness" ? "brightness_low" : lens.sound && !lens.info.muted ? "volume_down" : lens.icon
                fallback: lens.fallback
                text: Tr.t(lens.info.muted ? "Unmute" : "Mute") + " · " + lens.title
                iconSize: 16; ink: lens.pal.fg; highlight: lens.pal.track
                onClicked: lens.modelTile.activated()
            }
            Basic.Slider {
                id: level
                anchors.left: low.right
                anchors.right: high.left
                anchors.verticalCenter: low.verticalCenter
                height: 32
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
                    position: level.visualPosition
                    engaged: level.hovered || level.pressed || level.visualFocus
                    muted: !!lens.info.muted
                    ink: lens.pal.fg
                    track: lens.pal.track
                }
            }
            GlassButton {
                id: high
                anchors.right: parent.right; anchors.rightMargin: 7
                width: visible ? 32 : 9; height: width
                y: low.y
                visible: lens.sound || lens.key === "brightness"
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
                x: 13; y: (lens.tall ? 13 : (parent.height - height) / 2)
                width: 38; height: width
                radius: 8
                color: lens.pal.track
                ShapeImage {
                    anchors.fill: parent
                    source: Player.art; kind: "square"
                    visible: source !== ""
                }
                MIcon { anchors.centerIn: parent; visible: !Player.art; size: 21; name: "music_note"; glyph: "\uf001"; color: lens.pal.fg }
            }
            Label {
                x: lens.tall ? cover.x : cover.x + cover.width + 9
                y: lens.tall ? parent.height - 66 : (parent.height - height) / 2
                width: parent.width - x - 10 - (lens.tall ? 0 : transport.width)
                text: Player.has ? Player.title : Tr.t("Not Playing")
            }
            Row {
                id: transport
                width: lens.tall ? parent.width - 18 : 108
                x: parent.width - width - 9
                y: parent.height - height - (lens.tall ? 8 : 13)
                Repeater {
                    model: [
                        ["skip_previous", "\uf048", Tr.t("Previous"), Player.p?.canGoPrevious],
                        [Player.playing ? "pause" : "play_arrow", Player.playing ? "\uf04c" : "\uf04b", Tr.t(Player.playing ? "Pause" : "Play"), Player.p?.canTogglePlaying],
                        ["skip_next", "\uf051", Tr.t("Next"), Player.p?.canGoNext]
                    ]
                    delegate: GlassButton {
                        required property var modelData
                        required property int index
                        width: transport.width / 3; height: 36
                        symbol: modelData[0]; fallback: modelData[1]
                        text: modelData[2]
                        enabled: !!modelData[3]
                        opacity: enabled ? 1 : 0.55
                        iconSize: index === 1 ? 25 : 19
                        ink: lens.pal.fg; highlight: lens.pal.track
                        onClicked: index === 0 ? Player.prev() : index === 1 ? Player.toggle() : Player.next()
                    }
                }
            }
        }
    }
}
