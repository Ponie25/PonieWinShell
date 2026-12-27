import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0

// VolumeMenu.qml @ f311fd2, default Windows endpoints.
Window {
    required property var host
    signal finished()
    id: vm
    // Minimal mode: the bar's own tinted surface, so the menu matches the bar (V5.02: it was near black)
    NPal { id: sqPal; theme: "shell"; alpha: 0.94 }
    property bool open: false
    property real t: 0
    // t runs evenly; the menu eases on its own: it grows out of the bar (quick start, soft landing) and
    // folds back up quickly when it closes
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(vm.open ? 520 : 200); easing.type: Easing.Linear } }
    readonly property real et: Look.liquid ? Look.settle(t) : 1 - Math.pow(1 - t, 4)
    onOpenChanged: t = open ? 1 : 0

    readonly property color fg: Look.macMode ? sqPal.fg : "#F6F5F4"
    readonly property color dim: Look.macMode ? sqPal.dim : Qt.rgba(0.965, 0.961, 0.957, 0.6)
    readonly property color line: Look.macMode ? sqPal.line : Qt.rgba(1, 1, 1, 0.09)
    // your theme color: the filled part of the sliders, their knobs, the chosen output and microphone
    readonly property color acc: Look.macMode ? Look.macAccent : Look.accentHi
    readonly property color bg: Look.macMode ? sqPal.surface : Look.sq ? sqPal.minSurface : Qt.rgba(0.05, 0.05, 0.05, Look.flat ? 1 : 0.62)
    readonly property var bc: host.bc
    // V4.95: opened from the dock ("dock:SPACE" after the place): it opens above the dock, not by the bar
    property real dockSpace: -1
    readonly property bool fromDock: dockSpace >= 0
    readonly property bool atBottom: fromDock || bc.position === "bottom"
    readonly property real barSpace: fromDock ? dockSpace : ((bc.enabled === false ? 34 : (bc.height ? bc.height : 38)) + (bc.style === "flat" ? 0 : 16) + 8)
    property real cy: -1
    readonly property bool side: !fromDock && (bc.position === "left" || bc.position === "right")
    readonly property bool atRight: bc.position === "right"
    readonly property real sideSpace: (bc.enabled === false ? 34 : (bc.height ? bc.height + 4 : 42)) + (bc.style === "flat" ? 0 : 16) + 8
    property real cx: 0
    readonly property var sink: AudioBackend.hasOutput ? "speaker" : null
    readonly property var source: AudioBackend.hasMic ? "mic" : null
    flags: Qt.Popup | Qt.NoDropShadowWindowHint | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    readonly property int springPad: Look.popoverPad(card.width, card.height, 26)
    width: 2 * springPad + card.width + (side ? 26 : 0)
    height: 2 * springPad + card.height + (side ? 0 : 26)
    x: host.screenX - springPad + (side ? (atRight ? host.screenW - sideSpace - card.width : sideSpace - 26) : Math.max(12, Math.min(host.screenW - width + 2 * springPad - 12, cx - width / 2 + springPad)))
    y: host.screenY - springPad + (side ? Math.max(12, Math.min(host.screenH - height + 2 * springPad - 12, (cy < 0 ? host.screenH / 2 : cy) - 30)) : atBottom ? host.screenH - barSpace - card.height : barSpace - 26)
    PanelCloseTimer { id: closeT; panelOpen: vm.open }
    visible: open || (t > 0.01 && !closeT.done)
    onActiveChanged: if (!active) open = false
    function activateMenu() { requestActivate(); card.forceActiveFocus() }
    onVisibleChanged: {
        if (visible) Qt.callLater(activateMenu)
        else finished()
    }
    function setVol(n, v) { Vol.set(n, v) }
    // ---------- pieces ----------
    // a volume line: icon (click mutes), slider, percent
    component VolRow: Item {
        id: vr
        property var node: null
        enabled: node !== null
        property string text: ""
        property string iconName: "volume_up"
        property int glyph: 0xF057E
        property string iconSrc: ""
        readonly property real v: Vol.of(node)
        readonly property bool muted: node === "mic" ? Vol.micMuted : Vol.muted
        width: parent ? parent.width : 300; height: text !== "" ? 58 : 40
        Text { visible: vr.text !== ""; x: 46; y: 2; width: parent.width - 100; elide: Text.ElideRight; text: vr.text
            color: vm.dim; font.family: Fonts.main; font.pixelSize: 12 }
        Item {
            id: ib
            x: 6; width: 32; height: 32; y: parent.height - 36
            MIcon { visible: vr.iconSrc === ""; anchors.centerIn: parent; size: 20; color: vr.muted ? vm.dim : vm.fg
                name: vr.muted ? (vr.iconName === "mic" ? "mic_off" : "volume_off") : vr.iconName
                glyph: String.fromCodePoint(vr.muted ? (vr.iconName === "mic" ? 0xF036D : 0xF0581) : vr.glyph) }
            Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (10); color: Look.macMode && ibm.containsMouse ? Look.macHover : Qt.rgba(1, 1, 1, ibm.containsMouse ? 0.08 : 0) }
            MouseArea { id: ibm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: if (vr.node === "mic") Vol.toggleMic(); else if (vr.node) Vol.toggleMute() }
        }
        Item {
            id: track
            x: 46; width: parent.width - 46 - 54; height: 6; y: ib.y
            GlassRail {
                visible: Look.liquid
                anchors.fill: parent
                position: vr.v
                ink: vm.fg
                track: Qt.rgba(vm.fg.r, vm.fg.g, vm.fg.b, 0.18)
                muted: vr.muted
                engaged: sm.pressed || sm.containsMouse
            }
            Rectangle { visible: !Look.liquid; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6 * Look.sliderThick; radius: Look.sq ? 0 : height / 2; color: Qt.rgba(vm.acc.r, vm.acc.g, vm.acc.b, 0.18) }
            Rectangle { visible: !Look.liquid; anchors.verticalCenter: parent.verticalCenter; width: Math.max(height, parent.width * vr.v); height: 6 * Look.sliderThick; radius: Look.sq ? 0 : height / 2
                color: vr.muted ? (Look.macMode ? Look.macFaint : Qt.rgba(1, 1, 1, 0.3)) : vm.acc
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
                Behavior on width { enabled: Look.motionEnabled && !sm.pressed; NumberAnimation { duration: Look.motionDuration(120) } } }
            Rectangle { visible: !Look.liquid; x: parent.width * vr.v - width / 2; anchors.verticalCenter: parent.verticalCenter
                width: sm.pressed || sm.containsMouse ? 16 : 12; height: width; radius: Look.sq ? 0 : (width / 2); color: vr.muted ? vm.fg : vm.acc
                Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(100) } } }
            MouseArea {
                id: sm; anchors.fill: parent; anchors.topMargin: -10; anchors.bottomMargin: -10; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onPressed: function(m) { vm.setVol(vr.node, m.x / width) }
                onPositionChanged: function(m) { if (pressed) vm.setVol(vr.node, m.x / width) }
                onWheel: function(e) { vm.setVol(vr.node, vr.v + Look.notches(e) * 0.04) }
            }
        }
        Text { anchors.right: parent.right; anchors.rightMargin: 8; y: ib.y + (32 - height) / 2; text: Math.round(vr.v * 100) + "%"
            color: vm.fg; font.family: Fonts.main; font.pixelSize: 13; width: 42; horizontalAlignment: Text.AlignRight }
    }
    component Head: Text { color: vm.fg; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold; topPadding: 8; leftPadding: 8; opacity: 0.85 }

    Rectangle {
        id: card
        ShellGlass { id: menuGlass; dark: !sqPal.light; materialRole: "menu" }
        Frame { }      // V4.98 Minimal mode
        width: 380
        height: Math.min(col.implicitHeight + 28, vm.host.screenH - (vm.side ? 24 : vm.barSpace + 20))
        x: vm.springPad + (vm.side && !vm.atRight ? 26 : 0)
        y: vm.springPad + (vm.side || vm.atBottom ? 0 : 26)
        radius: Look.sq ? 0 : (20)
        color: vm.bg
        border.width: Look.golden && menuGlass.painted ? 0 : 1; border.color: vm.line
        clip: true
        opacity: Math.min(1, vm.et * 1.6)
        scale: Look.glassSprings ? Look.popoverScale(vm.et, width) : 0.9 + 0.1 * vm.et
        transformOrigin: vm.side ? (vm.atRight ? Item.Right : Item.Left) : (vm.atBottom ? Item.Bottom : Item.Top)
        // it comes out of the bar: down from a top bar, up from a bottom one, sideways from a bar on the side
        transform: Translate { x: vm.side ? (1 - vm.et) * (vm.atRight ? 26 : -26) : 0; y: vm.side ? 0 : (1 - vm.et) * (vm.atBottom ? 26 : -26) }
        Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(180); easing.type: Easing.OutCubic } }
        focus: true
        Keys.onEscapePressed: vm.open = false
        MouseArea { anchors.fill: parent; onWheel: function(e) { } }

        Flickable {
            anchors.fill: parent; anchors.margins: 14
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                spacing: 4

                Item {
                    width: parent.width; height: 34
                    MIcon { x: 8; anchors.verticalCenter: parent.verticalCenter; name: "graphic_eq"; glyph: String.fromCodePoint(0xF1450); size: 20; color: vm.acc }
                    Text { x: 40; anchors.verticalCenter: parent.verticalCenter; text: Tr.t("Sound"); color: vm.fg; font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Rectangle {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: pv.implicitWidth + 22; height: 28; radius: Look.sq ? 0 : (9)
                        color: Look.macMode ? (pvm.containsMouse ? sqPal.container : sqPal.track) : pvm.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                        Text { id: pv; anchors.centerIn: parent; text: Tr.t("More…"); color: vm.fg; font.family: Fonts.main; font.pixelSize: 12 }
                        MouseArea { id: pvm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { vm.open = false; Qt.openUrlExternally("ms-settings:sound") } }
                    }
                }

                VolRow { node: vm.sink; iconName: "volume_up"; glyph: 0xF057E }
                Head { text: Tr.t("Microphone"); visible: vm.source !== null }
                VolRow { visible: vm.source !== null; node: vm.source; iconName: "mic"; glyph: 0xF036C }
            }
        }
    }
}
