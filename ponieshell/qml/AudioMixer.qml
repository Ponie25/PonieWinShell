// AudioMixer.qml @ f311fd2, default output volume line.
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import PonieShell.Backend 1.0

Column {
    id: mixer
    enabled: AudioBackend.hasOutput
    required property var pal
    property bool glassCards: false
    spacing: glassCards ? 11 : 5
    readonly property real masterHeight: 98
    readonly property real streamHeight: 84
    // The initial page shows Output and three complete app cards.
    readonly property real pageHeight: masterHeight + 3 * (streamHeight + spacing)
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
    Divider { visible: !mixer.glassCards && Player.has }
    Item {
        visible: !mixer.glassCards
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
        readonly property bool master: nodes.length === 0
        readonly property bool card: mixer.glassCards
        readonly property bool stacked: card || (Look.liquid && label !== "" && width < 300)
        implicitHeight: card ? (master ? mixer.masterHeight : mixer.streamHeight) : stacked ? 58 : label ? 38 : 30
        Rectangle {
            visible: line.card
            anchors.fill: parent; radius: 26
            color: glass.painted ? "transparent" : mixer.pal.surface
            ControlGlass { id: glass; colors: mixer.pal; visible: line.card }
        }

        Item {
            id: identity
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: line.card ? -13 : line.stacked ? -15 : 0
            anchors.leftMargin: line.card ? 15 : 0
            width: line.card ? Math.max(0, percent.x - x - 4) : line.stacked ? line.width : line.label ? Math.min(line.width * 0.37, 156) : 0
            height: line.stacked ? 28 : parent.height
            visible: line.card || line.label !== ""
            Item {
                id: appBadge
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                width: line.card ? (line.master ? 36 : 30) : 23; height: width
                Rectangle {
                    anchors.fill: parent; radius: width / 2
                    visible: line.card && !artwork.visible
                    color: line.master ? (Look.macMode ? mixer.pal.primary : Look.systemBlue) : mixer.pal.track
                }
                Image {
                    id: artwork
                    anchors.centerIn: parent
                    width: line.card ? 23 : 17; height: width
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    source: line.appIcon
                    visible: status === Image.Ready
                }
                MIcon {
                    anchors.centerIn: parent; visible: !artwork.visible
                    name: line.master ? "speaker" : "graphic_eq"; glyph: "󰑐"
                    size: line.card ? 19 : 15; color: line.master ? (Look.macMode ? (line.card ? mixer.pal.inkPrimary : mixer.pal.fg) : "white") : mixer.pal.dim
                }
            }
            Text {
                anchors.left: appBadge.right; anchors.leftMargin: line.card ? 10 : 6
                anchors.right: parent.right; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: line.master ? (AudioBackend.hasOutput ? Tr.t("Output") : Tr.t("No audio output")) : line.label; color: mixer.pal.fg
                font.family: Fonts.main; font.pixelSize: line.card ? (line.master ? 16 : 14) : 12
                font.weight: line.card ? Font.DemiBold : Font.Medium
            }
        }
        MixerButton {
            id: muteButton
            anchors.left: line.card ? undefined : line.stacked ? parent.left : identity.right
            anchors.right: line.card ? parent.right : undefined; anchors.rightMargin: line.card ? 12 : 0
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: line.card ? -13 : line.stacked ? 14 : 0
            width: line.card ? 32 : 26; height: 30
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
            anchors.left: line.card ? parent.left : muteButton.right; anchors.leftMargin: line.card ? 18 : 7
            anchors.right: line.card ? parent.right : percent.left; anchors.rightMargin: line.card ? 18 : 9
            anchors.verticalCenter: line.card ? parent.verticalCenter : muteButton.verticalCenter
            anchors.verticalCenterOffset: line.card ? (line.master ? 22 : 17) : 0
            height: 30
            padding: 0
            wheelEnabled: false
            value: line.level
            Accessible.name: line.label || Tr.t("Output volume")
            onMoved: {
                if (!line.nodes.length) Vol.set(null, value)
                for (const node of line.nodes) AudioBackend.volumeApp(node.id, Vol.pw(value))
            }
            hoverEnabled: true
            GlassRail {
                visible: Look.liquid
                anchors.fill: parent
                position: slider.visualPosition
                engaged: slider.hovered || slider.pressed || slider.visualFocus
                ink: mixer.pal.fg
                track: mixer.pal.track
                muted: !!line.muted
            }
            background: Rectangle {
                visible: !Look.liquid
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
                visible: !Look.liquid
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: slider.height / 2 - height / 2
                width: slider.visualFocus || slider.pressed ? 10 : 7; height: width
                radius: Look.sq ? 0 : width / 2
                color: line.muted ? mixer.pal.dim : mixer.pal.primary
            }
        }
        Text {
            id: percent
            anchors.right: line.card ? muteButton.left : parent.right
            anchors.rightMargin: 5
            anchors.verticalCenter: line.card ? identity.verticalCenter : slider.verticalCenter
            width: 36; horizontalAlignment: Text.AlignRight
            text: Math.round(slider.value * 100) + "%"; color: mixer.pal.dim
            font.family: Fonts.numbers; font.pixelSize: line.card ? 12 : 11
        }
    }
    VolumeLine { width: mixer.width; nodes: [] }
    Divider { visible: !mixer.glassCards }
    Heading { visible: !mixer.glassCards; topPadding: 3; text: Tr.t("Apps") }
    Rectangle {
        visible: mixer.apps.length === 0
        width: mixer.width; height: mixer.glassCards ? Math.max(mixer.streamHeight, hint.implicitHeight + 24) : hint.implicitHeight
        radius: 26
        color: !mixer.glassCards || emptyGlass.painted ? "transparent" : mixer.pal.surface
        ControlGlass { id: emptyGlass; colors: mixer.pal; visible: mixer.glassCards }
        Caption {
            id: hint
            anchors.centerIn: parent; width: mixer.width - (mixer.glassCards ? 32 : 0)
            horizontalAlignment: mixer.glassCards ? Text.AlignHCenter : Text.AlignLeft
            text: Tr.t("No apps playing audio")
        }
    }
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
