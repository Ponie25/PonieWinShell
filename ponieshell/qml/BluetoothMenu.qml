import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0

// BluetoothMenu.qml @ f311fd2. Windows handles credentials and pairing.
Window {
    required property var host
    signal finished()
    id: wm
    // Minimal mode: the bar's own tinted surface, so the menu matches the bar (V5.02: it was near black)
    NPal { id: sqPal; theme: "shell"; alpha: 0.94 }
    property bool open: false
    property real t: 0
    // t runs evenly; the menu eases on its own: it grows out of the bar (quick start, soft landing) and
    // folds back up quickly when it closes
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(wm.open ? 520 : 200); easing.type: Easing.Linear } }
    readonly property real et: Look.liquid ? Look.settle(t) : 1 - Math.pow(1 - t, 4)
    onOpenChanged: {
        t = open ? 1 : 0
        if (open) {
            msg = ""
            PowerBackend.refreshControls()
            refresh()
        }
    }

    // ---------- look ----------
    readonly property color fg: Look.macMode ? sqPal.fg : "#F6F5F4"
    readonly property color dim: Look.macMode ? sqPal.dim : Qt.rgba(0.965, 0.961, 0.957, 0.6)
    readonly property color line: Look.macMode ? sqPal.line : Qt.rgba(1, 1, 1, 0.09)
    readonly property color hot: Look.macMode ? Look.macHover : Qt.rgba(1, 1, 1, 0.07)
    readonly property real alpha: Look.flat ? 1 : 0.62
    readonly property color bg: Look.macMode ? sqPal.surface : Look.sq ? sqPal.minSurface : Qt.rgba(0.05, 0.05, 0.05, alpha)
    readonly property var bc: host.bc
    // V4.95: opened from the dock ("dock:SPACE" after the place): it opens above the dock, not by the bar
    property real dockSpace: -1
    readonly property bool fromDock: dockSpace >= 0
    readonly property bool atBottom: fromDock || bc.position === "bottom"
    readonly property real barSpace: fromDock ? dockSpace : ((bc.enabled === false ? 34 : (bc.height ? bc.height : 38)) + (bc.style === "flat" ? 0 : 16) + 8)

    // ---------- data ----------
    property real cx: 0
    // the bar on the left or right edge (VBar.qml): the menu opens beside the bar, level with the icon (cy)
    property real cy: -1
    readonly property bool side: !fromDock && (bc.position === "left" || bc.position === "right")
    readonly property bool atRight: bc.position === "right"
    readonly property real sideSpace: (bc.enabled === false ? 34 : (bc.height ? bc.height + 4 : 42)) + (bc.style === "flat" ? 0 : 16) + 8
    readonly property bool radio: PowerBackend.controls.bluetooth === true
    property var nets: []
    property string msg: ""
    property bool scanning: false
    readonly property int cardW: 360
    readonly property int rowH: 54
    readonly property int maxRows: 7

    flags: Qt.Popup | Qt.NoDropShadowWindowHint | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    readonly property int springPad: Look.popoverPad(card.width, card.height, 26)
    width: 2 * springPad + card.width + (side ? 26 : 0)
    height: 2 * springPad + card.height + (side ? 0 : 26)
    x: host.screenX - springPad + (side ? (atRight ? host.screenW - sideSpace - card.width : sideSpace - 26) : Math.max(12, Math.min(host.screenW - width + 2 * springPad - 12, cx - width / 2 + springPad)))
    y: host.screenY - springPad + (side ? Math.max(12, Math.min(host.screenH - height + 2 * springPad - 12, (cy < 0 ? host.screenH / 2 : cy) - 30)) : atBottom ? host.screenH - barSpace - card.height : barSpace - 26)
    PanelCloseTimer { id: closeT; panelOpen: wm.open }
    visible: open || (t > 0.01 && !closeT.done)
    onActiveChanged: if (!active) open = false
    function activateMenu() { requestActivate(); card.forceActiveFocus() }
    onVisibleChanged: {
        if (visible) Qt.callLater(activateMenu)
        else finished()
    }
    onRadioChanged: {
        if (radio) refresh()
        else { nets = []; netsJs = ""; msg = "" }
    }
    function refresh() { if (open && radio) PowerBackend.wireless("bluetooth", "", "") }
    Timer { id: refreshTimer; interval: 700; onTriggered: wm.refresh() }
    Timer { interval: 4000; running: wm.open && wm.radio; repeat: true; onTriggered: wm.refresh() }
    Connections {
        target: PowerBackend
        function onWirelessReady(kind, action, rows, error) {
            if (kind !== "bluetooth") return
            wm.scanning = false
            if (!wm.open || !wm.radio) return
            wm.msg = error
            if (error) {
                if (!action) { wm.nets = []; wm.netsJs = "" }
                return
            }
            if (action) {
                refreshTimer.interval = action === "scan" ? 2500 : 700
                refreshTimer.restart()
            }
            if (!action || action === "scan") wm.parse(rows)
        }
    }
    function parse(rows) {
        const list = rows.slice()
        list.sort(function(a, b) { return a.active !== b.active ? (a.active ? -1 : 1) : (a.paired !== b.paired ? (a.paired ? -1 : 1) : a.name.localeCompare(b.name)) })
        // V4.94: only when something changed (every read made all the rows again: they flashed in every 4 s)
        const js = JSON.stringify(list)
        if (js === netsJs) return
        netsJs = js
        nets = list
    }
    property string netsJs: ""
    function scan() { if (!scanning) scanning = PowerBackend.wireless("bluetooth", "scan", "") }
    function pick(n) { open = false; Qt.openUrlExternally("ms-settings:bluetooth") }
    function iconOf(n) {
        const i = n.icon
        if (i.indexOf("headphone") >= 0 || i.indexOf("headset") >= 0) return ["headphones", 0xF02CB]
        if (i.indexOf("audio") >= 0) return ["speaker", 0xF04C3]
        if (i.indexOf("keyboard") >= 0) return ["keyboard", 0xF030C]
        if (i.indexOf("mouse") >= 0) return ["mouse", 0xF037D]
        if (i.indexOf("gaming") >= 0) return ["sports_esports", 0xF0297]
        if (i.indexOf("phone") >= 0) return ["smartphone", 0xF011C]
        if (i.indexOf("computer") >= 0) return ["computer", 0xF0379]
        return ["bluetooth", 0xF00AF]
    }
    readonly property int shown: Math.min(Math.max(nets.length, 1), maxRows)
    readonly property real listH: shown * rowH + (nets.length === 0 && radio && scanning ? 52 : 0)
    Rectangle {
        id: card
        ShellGlass { id: menuGlass; dark: !sqPal.light; materialRole: "menu" }
        Frame { }      // V4.98 Minimal mode
        width: wm.cardW
        height: head.height + 14 + wm.listH + (wm.msg !== "" ? (wm.msg.length > 52 ? 48 : 34) : 0) + 14
        Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
        x: wm.springPad + (wm.side && !wm.atRight ? 26 : 0)
        y: wm.springPad + (wm.side || wm.atBottom ? 0 : 26)
        radius: Look.sq ? 0 : (20)
        color: wm.bg
        border.width: Look.golden && menuGlass.painted ? 0 : 1; border.color: wm.line
        opacity: Math.min(1, wm.et * 1.6)
        scale: Look.glassSprings ? Look.popoverScale(wm.et, width) : 0.9 + 0.1 * wm.et
        transformOrigin: wm.side ? (wm.atRight ? Item.Right : Item.Left) : (wm.atBottom ? Item.Bottom : Item.Top)
        // it comes out of the bar: down from a top bar, up from a bottom one, sideways from a bar on the side
        transform: Translate { x: wm.side ? (1 - wm.et) * (wm.atRight ? 26 : -26) : 0
                               y: wm.side ? 0 : (1 - wm.et) * (wm.atBottom ? 26 : -26) }
        focus: true
        Keys.onEscapePressed: wm.open = false
        MouseArea { anchors.fill: parent }

        // ---------- header: title, rescan, Wi-Fi switch ----------
        Item {
            id: head
            x: 18; y: 14; width: parent.width - 36; height: 36
            MIcon { id: hi; name: wm.radio ? "bluetooth" : "bluetooth_disabled"; glyph: String.fromCodePoint(wm.radio ? 0xF00AF : 0xF00B2); size: 22; color: wm.fg; anchors.verticalCenter: parent.verticalCenter }
            Text { x: 34; anchors.verticalCenter: parent.verticalCenter; text: Tr.t("Bluetooth"); color: wm.fg; font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.DemiBold }
            Item {   // rescan
                id: rs
                anchors.right: sw.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                width: 30; height: 30; visible: wm.radio
                MIcon { id: ri; anchors.centerIn: parent; name: "refresh"; glyph: String.fromCodePoint(0xF0450); size: 18; color: rsm.containsMouse ? wm.fg : wm.dim
                    RotationAnimation on rotation { id: spin; running: false; from: 0; to: 360; duration: Look.golden ? Look.motionDuration(700) : 700; easing.type: Easing.OutCubic } }
                MouseArea { id: rsm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { if (!Look.golden || Look.motionEnabled) spin.restart(); wm.scan() } }
            }
            Rectangle {   // the switch
                id: sw
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 42; height: 24; radius: Look.sq ? 0 : (12)
                color: wm.radio ? (Look.macMode ? Look.systemGreen : Look.accentHi) : Look.macMode ? sqPal.track : Qt.rgba(1, 1, 1, 0.14)
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
                Rectangle { y: 3; x: wm.radio ? 21 : 3; width: 18; height: 18; radius: Look.sq ? 0 : (9); color: Look.macMode ? sqPal.inkPrimary : wm.radio ? "#0d0d0d" : "#F6F5F4"
                    MIcon { anchors.centerIn: parent; visible: Look.switchIcons; size: 12
                        name: wm.radio ? "check" : "close"; glyph: wm.radio ? "" : ""
                        color: Look.macMode ? Look.macAccent : wm.radio ? Look.accentHi : "#0d0d0d" }
                    Behavior on x { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } } }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { Sfx.play(wm.radio ? "switch-off" : "switch-on"); PowerBackend.setRadio("bluetooth", !wm.radio) } }
            }
        }

        // ---------- networks ----------
        Text {
            visible: wm.nets.length === 0 && wm.msg === ""
            x: 18; y: head.height + 24; width: parent.width - 36; horizontalAlignment: Text.AlignHCenter
            text: wm.radio ? (wm.scanning ? Tr.t("Looking for devices…") : Tr.t("No devices. Press refresh to search")) : Tr.t("Bluetooth is off")
            color: wm.dim; font.family: Fonts.main; font.pixelSize: 13
        }
        // while it looks: your shape (Settings > Appearance > Shapes) turns and breathes
        Blob {
            visible: wm.nets.length === 0 && wm.radio && wm.scanning
            anchors.horizontalCenter: parent.horizontalCenter
            y: head.height + 54
            width: 34; height: 34
            kind: Look.shape
            color: Look.macMode ? sqPal.dim : Qt.rgba(1, 1, 1, 0.75)
            RotationAnimation on rotation { from: 0; to: 360; duration: 2200; loops: Animation.Infinite; running: Look.motionEnabled && wm.open && wm.scanning }
            SequentialAnimation on scale { running: Look.motionEnabled && wm.open && wm.scanning; loops: Animation.Infinite
                NumberAnimation { to: 0.8; duration: 700; easing.type: Easing.InOutSine } NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine } }
        }
        Flickable {
            id: fl
            x: 8; y: head.height + 22
            width: parent.width - 16; height: wm.listH
            contentHeight: listCol.height
            clip: true
            interactive: false
            boundsBehavior: Flickable.StopAtBounds
            NumberAnimation { id: flAnim; target: fl; property: "contentY"; duration: Look.golden ? Look.motionDuration(150) : 150; easing.type: Easing.OutCubic }
            WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(e) {
                    if (e.pixelDelta.y !== 0) { flAnim.stop(); fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - e.pixelDelta.y)); return }
                    const base = flAnim.running ? flAnim.to : fl.contentY
                    const to = Math.max(0, Math.min(fl.contentHeight - fl.height, base - e.angleDelta.y * 1.4))
                    flAnim.stop(); flAnim.from = fl.contentY; flAnim.to = to; flAnim.start()
                } }
            Column {
                id: listCol
                width: fl.width
                Repeater {
                    model: wm.radio ? wm.nets : []
                    delegate: Item {
                        id: row
                        width: listCol.width
                        height: wm.rowH
                        Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200); easing.type: Easing.OutCubic } }
                        opacity: 0
                        property real slide: 10
                        transform: Translate { y: row.slide }
                        Component.onCompleted: enter.start()
                        SequentialAnimation { id: enter
                            PauseAnimation { duration: Look.golden ? Look.motionDuration(Math.min(index, 8) * 22) : Math.min(index, 8) * 22 }
                            ParallelAnimation {
                                NumberAnimation { target: row; property: "opacity"; to: 1; duration: Look.golden ? Look.motionDuration(200) : 200 }
                                NumberAnimation { target: row; property: "slide"; to: 0; duration: Look.golden ? Look.motionDuration(260) : 260; easing.type: Easing.OutCubic }
                            }
                        }
                        Rectangle {
                            x: 0; y: 2; width: parent.width; height: parent.height - 4; radius: Look.sq ? 0 : (14)
                            color: modelData.active ? (Look.macMode ? sqPal.container : Qt.rgba(1, 1, 1, 0.1)) : (rm.containsMouse ? wm.hot : "transparent")
                            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(120) } }
                        }
                        MouseArea { id: rm; x: 0; y: 0; width: parent.width; height: wm.rowH; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wm.pick(modelData) }
                        MIcon { x: 14; y: (wm.rowH - height) / 2; size: 22; color: modelData.active ? (Look.macMode ? Look.macAccent : Look.accentHi) : wm.fg
                            name: wm.iconOf(modelData)[0]; glyph: String.fromCodePoint(wm.iconOf(modelData)[1]) }
                        Column {
                            x: 50; y: (wm.rowH - height) / 2; spacing: 2
                            width: parent.width - 50 - 60
                            Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: modelData.name; color: wm.fg; font.family: Fonts.main; font.pixelSize: 14; font.weight: modelData.active ? Font.DemiBold : Font.Normal }
                            Text { visible: text !== ""; width: parent.width; elide: Text.ElideRight; color: modelData.active ? (Look.macMode ? Look.macAccent : Look.accentHi) : wm.dim; font.family: Fonts.main; font.pixelSize: 11
                                text: modelData.active ? Tr.t("Connected") : (modelData.paired ? Tr.t("Paired") : Tr.t("Tap to pair")) }
                        }
                    }
                }
            }
        }

        // ---------- an error, if there was one ----------
        Text {
            visible: wm.msg !== ""
            x: 18; y: parent.height - 14 - height; width: parent.width - 36
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            textFormat: Text.PlainText; text: wm.msg; color: Look.macMode && Look.macLight ? "#ff3b30" : "#ff8a8a"; font.family: Fonts.main; font.pixelSize: 12
        }
    }
}
