import QtQuick
import QtQuick.Controls

Item {
    id: player
    required property var pal
    property bool dense: false
    property bool stacked: false
    visible: Player.has
    implicitHeight: stacked ? 124 : (dense ? 44 : (Player.length > 0 ? 76 : 55))

    Instantiator {
        model: player.visible ? 1 : 0
        delegate: QtObject { Component.onCompleted: Player.hold(); Component.onDestruction: Player.release() }
    }
    component Transport: AbstractButton {
        id: button
        property string symbol: ""
        property string glyph: ""
        property bool primary: false
        width: primary ? 34 : 28; height: 32
        hoverEnabled: true
        padding: 0
        Accessible.name: text
        background: Rectangle {
            radius: Look.sq ? 0 : height / 2
            border.width: button.primary ? 1 : 0
            border.color: player.pal.track
            color: button.hovered || button.visualFocus || button.pressed ? player.pal.track : "transparent"
        }
        contentItem: MIcon {
            name: button.symbol; glyph: button.glyph; filled: true; size: 17
            color: button.primary || button.hovered ? player.pal.fg : player.pal.dim
            opacity: button.enabled ? 1 : 0.45
        }
    }
    ShapeImage {
        id: cover
        y: player.dense ? Math.round((player.height - height) / 2) : 3
        width: player.dense || player.stacked ? 38 : 47; height: width
        kind: Look.shape; source: Player.art
        empty: player.pal.container; fallbackColor: player.pal.inkContainer
    }
    Column {
        anchors.left: cover.right; anchors.leftMargin: 11
        anchors.right: player.stacked ? parent.right : transport.left; anchors.rightMargin: player.stacked ? 0 : 8
        anchors.verticalCenter: cover.verticalCenter
        spacing: 2
        Text {
            width: parent.width; elide: Text.ElideRight
            text: Player.title; color: player.pal.fg
            font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold
        }
        Text {
            width: parent.width; elide: Text.ElideRight
            text: Player.artist || (Player.p ? Player.p.identity : "")
            color: player.pal.dim; font.family: Fonts.main; font.pixelSize: 12
        }
    }
    Row {
        id: transport
        anchors.right: player.stacked ? undefined : parent.right; anchors.rightMargin: 1
        anchors.horizontalCenter: player.stacked ? parent.horizontalCenter : undefined
        anchors.verticalCenter: player.stacked ? undefined : cover.verticalCenter
        y: player.stacked ? 51 : 0
        spacing: 2
        Transport {
            text: Tr.t("Previous"); symbol: "skip_previous"; glyph: "\uf048"
            enabled: !!Player.p && Player.p.canGoPrevious
            onClicked: Player.prev()
        }
        Transport {
            primary: true
            text: Player.playing ? Tr.t("Pause") : Tr.t("Play")
            symbol: Player.playing ? "pause" : "play_arrow"; glyph: Player.playing ? "\uf04c" : "\uf04b"
            enabled: !!Player.p && Player.p.canTogglePlaying
            onClicked: Player.toggle()
        }
        Transport {
            text: Tr.t("Next"); symbol: "skip_next"; glyph: "\uf051"
            enabled: !!Player.p && Player.p.canGoNext
            onClicked: Player.next()
        }
    }
    Text {
        id: elapsed
        x: 1; y: player.stacked ? 104 : 55; width: 32
        visible: !player.dense && Player.length > 0
        text: Player.clock(Player.pos); color: player.pal.dim
        font.family: Fonts.numbers; font.pixelSize: 11
    }
    WavyLine {
        anchors.left: elapsed.right; anchors.right: duration.left; anchors.rightMargin: 7
        anchors.verticalCenter: elapsed.verticalCenter
        height: 12
        visible: !player.dense && Player.length > 0
        value: Player.frac; moving: Player.playing; seekable: !!Player.p && Player.p.canSeek && Player.length > 0
        color: player.pal.primary; track: player.pal.track
        onMoved: v => Player.seekTo(v)
    }
    Text {
        id: duration
        anchors.right: parent.right; anchors.rightMargin: 3
        anchors.verticalCenter: elapsed.verticalCenter
        width: 32; horizontalAlignment: Text.AlignRight
        text: Player.length > 0 ? Player.clock(Player.length) : ""
        color: player.pal.dim; font.family: Fonts.numbers; font.pixelSize: 11
    }
}
