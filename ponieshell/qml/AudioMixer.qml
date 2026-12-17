// AudioMixer.qml @ f311fd2, default output volume line.
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import PonieShell.Backend 1.0

Column {
    id: mixer
    enabled: AudioBackend.hasOutput
    required property var pal
    spacing: 5
    component Divider: Rectangle {
        width: mixer.width
        height: 1
        color: mixer.pal.track
    }
    component Heading: Text {
        color: mixer.pal.fg
        font.family: Fonts.main
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }
    component MixerButton: AbstractButton {
        id: button
        property string symbol: ""
        property string glyph: ""
        property bool selected: false
        readonly property bool highlighted: hovered || visualFocus || pressed
        readonly property color ink: highlighted || selected ? mixer.pal.fg : mixer.pal.dim
        hoverEnabled: true
        padding: 0
        Accessible.name: text
        background: Rectangle {
            radius: Look.sq ? 0 : 8
            color: button.highlighted ? mixer.pal.track : "transparent"
        }
        contentItem: MIcon {
            name: button.symbol; glyph: button.glyph; color: button.ink; size: 16
        }
    }
    Divider { visible: Player.has }
    Item {
        width: mixer.width; height: 32
        Heading {
            id: outputLabel
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: Tr.t("Output")
        }
    }
    Component.onCompleted: AudioBackend.holdMixer()
    Component.onDestruction: AudioBackend.releaseMixer()
    readonly property var streams: AudioBackend.appStreams
    readonly property var levels: AudioBackend.appLevels
    readonly property var apps: {
        const groups = new Map()
        for (const node of streams) {
            if (!node.ready) continue
            const p = node.properties
            if (node.name === "quickshell" && p["media.role"] === "Notification") continue
            const name = p["application.name"] || node.description || node.name
            const key = p["application.id"] || JSON.stringify([p["application.process.binary"] || node.name, name])
            if (!groups.has(key)) groups.set(key, {
                key, name, icon: p["application.icon-name"] || "", nodes: []
            })
            groups.get(key).nodes.push(node)
        }
        return Array.from(groups.values()).sort((a, b) => a.name.localeCompare(b.name))
    }
    component Caption: Text {
        color: mixer.pal.dim
        font.family: Fonts.main
        font.pixelSize: 12
        wrapMode: Text.Wrap
    }
    component VolumeLine: Item {
        id: line
        required property var nodes
        property string label: ""
        property string appIcon: ""
        readonly property real level: nodes.length ? nodes.reduce((level, n) =>
            Math.max(level, Vol.ui(mixer.levels[n.id]?.volume ?? 0)), 0) : Vol.level
        readonly property bool muted: nodes.length ? nodes.every(n => mixer.levels[n.id]?.muted) : Vol.muted
        implicitHeight: label ? 38 : 30

        Item {
            id: identity
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            width: line.label ? Math.min(line.width * 0.37, 156) : 0
            height: parent.height
            visible: line.label !== ""
            Item {
                id: appBadge
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: 23; height: 23
                Image {
                    id: artwork
                    anchors.centerIn: parent
                    width: 17; height: 17
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    source: line.appIcon
                    visible: status === Image.Ready
                }
                MIcon {
                    anchors.centerIn: parent; visible: !artwork.visible
                    name: "graphic_eq"; glyph: "󰑐"; size: 15; color: mixer.pal.dim
                }
            }
            Text {
                anchors.left: appBadge.right; anchors.leftMargin: 6
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: line.label; color: mixer.pal.fg
                font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium
            }
        }
        MixerButton {
            id: muteButton
            anchors.left: identity.right; anchors.verticalCenter: parent.verticalCenter
            width: 26; height: 30
            text: line.muted ? Tr.t("Unmute") : Tr.t("Mute")
            symbol: line.muted ? "volume_off" : "volume_up"
            glyph: line.muted ? "󰖁" : "󰕾"
            onClicked: {
                const mute = !line.muted
                if (!line.nodes.length) Vol.toggleMute()
                for (const node of line.nodes) AudioBackend.muteApp(node.id, mute)
            }
            ToolTip.visible: hovered
            ToolTip.delay: 600
            ToolTip.text: text
        }
        Basic.Slider {
            id: slider
            anchors.left: muteButton.right; anchors.leftMargin: 7
            anchors.right: percent.left; anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            height: 30
            padding: 0
            wheelEnabled: false
            value: line.level
            Accessible.name: line.label || Tr.t("Output volume")
            onMoved: {
                if (!line.nodes.length) Vol.set(null, value)
                for (const node of line.nodes) AudioBackend.volumeApp(node.id, Vol.pw(value))
            }
            background: Rectangle {
                x: slider.leftPadding; y: slider.height / 2 - height / 2
                width: slider.availableWidth; height: 3 * Look.sliderThick
                radius: Look.sq ? 0 : height / 2
                color: mixer.pal.track
                Rectangle {
                    width: parent.width * slider.visualPosition; height: parent.height
                    radius: parent.radius; color: line.muted ? mixer.pal.dim : mixer.pal.primary
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: slider.height / 2 - height / 2
                width: slider.visualFocus || slider.pressed ? 10 : 7; height: width
                radius: Look.sq ? 0 : width / 2
                color: line.muted ? mixer.pal.dim : mixer.pal.primary
            }
        }
        Text {
            id: percent
            anchors.right: parent.right
            anchors.rightMargin: 5
            anchors.verticalCenter: slider.verticalCenter
            width: 36; horizontalAlignment: Text.AlignRight
            text: Math.round(slider.value * 100) + "%"; color: mixer.pal.dim
            font.family: Fonts.numbers; font.pixelSize: 11
        }
    }
    VolumeLine { width: mixer.width; nodes: [] }
    Divider {}
    Heading { topPadding: 3; text: Tr.t("Apps") }
    Caption { visible: mixer.apps.length === 0; width: mixer.width; text: Tr.t("No apps playing audio") }
    Repeater {
        model: mixer.apps
        delegate: VolumeLine {
            required property var modelData
            width: mixer.width
            label: modelData.name
            appIcon: modelData.icon
            nodes: modelData.nodes
        }
    }
}
