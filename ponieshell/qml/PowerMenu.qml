import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0

// The power menu: click the power icon on the bar and it drops down under it.
// Lock, Sleep, Log out, Restart, Shut down. The last three need a second click, so nothing happens by accident.
Window {
    required property var host
    signal finished()
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    // Bound the swapchain to the card and its complete translated path.
    readonly property real travel: 26
    readonly property int springPad: Look.popoverPad(card.width, card.height, travel)
    width: 2 * springPad + card.width + (side ? travel : 0); height: 2 * springPad + card.height + (side ? 0 : travel)
    x: host.screenX - springPad + (side ? (atRight ? host.screenW - sideSpace - card.width : sideSpace - travel) : Math.max(12, Math.min(host.screenW - width + 2 * springPad - 12, cx - width / 2 + springPad)))
    y: host.screenY - springPad + (side ? Math.max(12, Math.min(host.screenH - height + 2 * springPad - 12, (cy < 0 ? host.screenH / 2 : cy) - 30)) : atBottom ? host.screenH - barSpace - card.height : barSpace - travel)
    function activatePanel() { if (open) requestActivate() }
    onVisibleChanged: {
        if (visible) Qt.callLater(activatePanel)
        else finished()
    }
    onActiveChanged: if (!active) open = false
    onClosing: open = false
    id: pw
    // Minimal mode: the bar's own tinted surface, so the menu matches the bar (V5.02: it was near black)
    NPal { id: sqPal; backgroundTone: menuGlass.backgroundTone; theme: "shell"; alpha: 0.94 }
    property bool open: false
    property real t: 0
    // t runs evenly; the menu eases on its own: it grows out of the bar (quick start, soft landing) and
    // folds back up quickly when it closes
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(pw.open ? 520 : 200); easing.type: Easing.Linear } }
    readonly property real et: Look.liquid ? Look.settle(t) : 1 - Math.pow(1 - t, 4)
    onOpenChanged: t = open ? 1 : 0

    readonly property color fg: Look.macMode ? sqPal.fg : "#F6F5F4"
    readonly property color dim: Look.macMode ? sqPal.dim : Qt.rgba(0.965, 0.961, 0.957, 0.6)
    readonly property color line: Look.macMode ? sqPal.line : Qt.rgba(1, 1, 1, 0.09)
    readonly property color bg: Look.macMode ? sqPal.surface : Look.sq ? sqPal.minSurface : Qt.rgba(0.05, 0.05, 0.05, Look.flat ? 1 : 0.62)
    readonly property var bc: host.bc
    // V4.95: opened from the dock ("dock:SPACE" after the place): it opens above the dock, not by the bar
    property real dockSpace: -1
    readonly property bool fromDock: dockSpace >= 0
    readonly property bool atBottom: fromDock || bc.position === "bottom"
    readonly property real barSpace: fromDock ? dockSpace : ((bc.enabled === false ? 34 : (bc.height ? bc.height : 38)) + (bc.style === "flat" ? 0 : 16) + 8)
    property real cx: 0
    // the bar on the left or right edge (VBar.qml): the menu opens beside the bar, level with the icon (cy)
    property real cy: -1
    readonly property bool side: !fromDock && (bc.position === "left" || bc.position === "right")
    readonly property bool atRight: bc.position === "right"
    readonly property real sideSpace: (bc.enabled === false ? 34 : (bc.height ? bc.height + 4 : 42)) + (bc.style === "flat" ? 0 : 16) + 8
    property string armed: ""          // the action that waits for its second click
    property int hover: -1

    readonly property var items: [
        { key: "lock", label: Tr.t("Lock"), icon: "lock", glyph: 0xF033E, ask: false },
        { key: "suspend", label: Tr.t("Sleep"), icon: "bedtime", glyph: 0xF0904, ask: false },
        { key: "logout", label: Tr.t("Log out"), icon: "logout", glyph: 0xF0343, ask: true },
        { key: "reboot", label: Tr.t("Restart"), icon: "restart_alt", glyph: 0xF0709, ask: true },
        { key: "poweroff", label: Tr.t("Shut down"), icon: "power_settings_new", glyph: 0xF0425, ask: true }
    ]
    function run(it) {
        if (it.ask && armed !== it.key) { armed = it.key; Sfx.play("click"); disarm.restart(); return }
        Sfx.play("select")
        closePanel()
        PowerBackend.requestAction(it.key)
    }
    Timer { id: disarm; interval: 3000; onTriggered: pw.armed = "" }

    function openPanel(x) { cx = x; armed = ""; open = true; card.forceActiveFocus() }
    function closePanel() { open = false; armed = "" }

    visible: open || (t > 0.01 && !closeT.done)
    // if the closing animation ever stalls (the compositor sent no frames for a moment), it still goes away
    PanelCloseTimer { id: closeT; panelOpen: open; interval: 600 }
    color: "transparent"
    MouseArea { anchors.fill: parent; onClicked: pw.closePanel() }

    Rectangle {
        id: card
        ShellGlass { id: menuGlass; sampleInk: true; dark: !sqPal.light; materialRole: "menu" }
        Frame { }      // V4.98 Minimal mode
        width: 220
        height: col.height + 16
        x: pw.springPad + (pw.side && !pw.atRight ? pw.travel : 0)
        y: pw.springPad + (pw.side || pw.atBottom ? 0 : pw.travel)
        radius: Look.sq ? 0 : 20
        color: pw.bg
        border.width: Look.golden && menuGlass.painted ? 0 : 1; border.color: pw.line
        opacity: Math.min(1, pw.et * 1.6)
        scale: Look.glassSprings ? Look.popoverScale(pw.et, width) : 0.9 + 0.1 * pw.et
        transformOrigin: pw.side ? (pw.atRight ? Item.Right : Item.Left) : (pw.atBottom ? Item.Bottom : Item.Top)
        // it comes out of the bar: down from a top bar, up from a bottom one, sideways from a bar on the side
        transform: Translate { x: pw.side ? (1 - pw.et) * (pw.atRight ? pw.travel : -pw.travel) : 0
                               y: pw.side ? 0 : (1 - pw.et) * (pw.atBottom ? pw.travel : -pw.travel) }
        focus: true
        Keys.onEscapePressed: pw.closePanel()
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: 8; y: 8; width: parent.width - 16
            Repeater {
                model: pw.items
                delegate: Item {
                    id: row
                    readonly property bool hot: pw.armed === modelData.key
                    readonly property bool danger: modelData.key === "poweroff" || modelData.key === "reboot"
                    readonly property bool red: modelData.key === "poweroff"           // Shut down is always red
                    width: col.width; height: 44
                    opacity: 0
                    property real slide: -8
                    transform: Translate { y: row.slide }
                    Component.onCompleted: enter.start()
                    SequentialAnimation { id: enter
                        PauseAnimation { duration: Look.golden ? Look.motionDuration(index * 28) : index * 28 }
                        ParallelAnimation {
                            NumberAnimation { target: row; property: "opacity"; to: 1; duration: Look.golden ? Look.motionDuration(180) : 180 }
                            NumberAnimation { target: row; property: "slide"; to: 0; duration: Look.golden ? Look.motionDuration(240) : 240; easing.type: Easing.OutCubic }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent; anchors.topMargin: 2; anchors.bottomMargin: 2; radius: Look.sq ? 0 : 13
                        color: row.hot ? (row.danger ? Qt.rgba(1, 0.42, 0.42, 0.22) : Look.macMode ? sqPal.container : Qt.rgba(1, 1, 1, 0.14)) : (rm.containsMouse ? (row.red ? Qt.rgba(1, 0.42, 0.42, 0.14) : Look.macMode ? Look.macHover : Qt.rgba(1, 1, 1, 0.07)) : "transparent")
                        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(140) } }
                    }
                    MIcon { x: 14; anchors.verticalCenter: parent.verticalCenter; size: 19; name: modelData.icon; glyph: String.fromCodePoint(modelData.glyph)
                        color: (row.hot && row.danger) || row.red ? (Look.macMode && Look.macLight ? "#93000a" : "#ff8a8a") : pw.fg }
                    Text { x: 46; anchors.verticalCenter: parent.verticalCenter; font.family: Fonts.main; font.pixelSize: 14
                        text: row.hot ? Tr.t("Click again: ") + modelData.label.toLowerCase() : modelData.label
                        color: (row.hot && row.danger) || row.red ? (Look.macMode && Look.macLight ? "#93000a" : "#ff8a8a") : pw.fg }
                    MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pw.run(modelData) }
                }
            }
        }
    }
}
