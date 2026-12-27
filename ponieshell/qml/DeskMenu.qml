import QtQuick
import PonieShell.Backend 1.0

// rice-desktop/DeskMenu.qml @ f311fd2
Window {
    required property var host
    title: "PonieShell Desktop Menu"
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    x: host.screenX; y: host.screenY; width: host.screenW; height: host.screenH
    visible: shown
    color: "transparent"
    onClosing: dismiss()
    onActiveChanged: if (!active && open && t === 1) dismiss()
    id: dm
    property bool editing: false              // the widget editor is on: the desktop is busy, no menu
    property bool open: false
    property real px: 0                       // where it was opened (in the screen)
    property real py: 0
    // Material 3 motion, like the control center: t runs evenly in time and every part eases on its own.
    // In: the card unfolds out of the pointer on emphasized-decelerate (a long, soft landing) with a slight
    // spring in size, its corners settle, then the rows come in one after another from below.
    // Out: a short emphasized-accelerate fade that sinks back a little.
    // t is moved by hand, with the length chosen right there (a Behavior with "open ? 900 : 170" sometimes started
    // before its length had switched, so after a few tries the opening ran in 0.17 s)
    property real t: 0
    NumberAnimation { id: tAnim; target: dm; property: "t"; easing.type: Easing.Linear }
    function animTo(v, ms) {
        tAnim.stop()
        if (!Look.motionEnabled) {
            t = v
            return
        }
        tAnim.from = t; tAnim.to = v
        tAnim.duration = Look.motionDuration(ms * Math.abs(v - t))
        tAnim.start()
    }
    // the window is put on the screen first; the animation starts a moment later, once the compositor shows it.
    // When it has faded out, the window goes away again (nothing over your games)
    property bool shown: false
    Timer { id: goT; interval: 90; onTriggered: if (dm.shown) { dm.open = true; dm.animTo(1, 900) } }
    onTChanged: if (!open && !goT.running && t < 0.005) shown = false
    function quart(p) { p = Math.max(0, Math.min(1, p)); return 1 - Math.pow(1 - p, 4) }
    function back(p) { p = Math.max(0, Math.min(1, p)); const c = 1.25; return 1 + (c + 1) * Math.pow(p - 1, 3) + c * Math.pow(p - 1, 2) }
    function accel(p) { p = Math.max(0, Math.min(1, p)); return p * p * p }
    readonly property real unfold: open ? quart(t / 0.62) : 1                       // 0 a small pill .. 1 all of it
    readonly property real spring: open ? (Look.liquid ? Look.settle(t / 0.6) : back(t / 0.6)) : 0.96 + 0.04 * t     // the size, a little bounce
    readonly property real fade: open ? Math.min(1, t * 6) : t * t
    function stg(i) { return open ? quart((t - 0.16 - i * 0.045) / 0.58) : 1 }
    // the motion of the parts you touch (state layers, switches): unhurried, never snappy
    readonly property int quick: 260
    readonly property int shape: 420

    NPal { id: pal; backgroundTone: surfaceGlass.backgroundTone; theme: "shell"; alpha: 0.8 }
    readonly property var backend: ConfigBackend.wallpapers
    readonly property bool wallsOn: backend.pickerEnabled
    property var walls: []
    property string current: ""
    function present(pt) {
        px = pt.x - x; py = pt.y - y
        if (shown && open) return
        shown = true
        if (Look.motionEnabled) goT.restart()
        else { open = true; animTo(1, 0) }
        raise(); requestActivate()
        if (wallsOn) backend.refresh()
        Sfx.play("click")
    }
    function dismiss() { goT.stop(); if (open) { open = false; animTo(0, 170) } else shown = false }
    Connections {
        target: dm.backend
        function onListed(result) {
            if (!dm.shown) return
            dm.current = result.current || ""
            const l = (result.walls || []).slice()
            l.sort((a,b) => (b.path === dm.current) - (a.path === dm.current))
            dm.walls = l.slice(0,24)
        }
        function onChanged() { if (dm.shown && dm.wallsOn) dm.backend.refresh() }
    }
    function setWall(path) { if (backend.command(["set", path])) dismiss() }
    function run(action) {
        dismiss()
        if (action === "terminal") ConfigBackend.openTerminal()
        else if (action === "lock") PowerBackend.requestAction("lock")
        else if (action === "widgets" || action === "rules" || action === "recorder") ConfigBackend.openSettings(action)
        else if (action === "snip") shot.restart()
        else ConfigBackend.runAction(action)
    }
    Timer { id: shot; interval: 300; onTriggered: ConfigBackend.runAction("snip") }
    component Tile: Rectangle {
        id: tl
        property string icon: ""
        property string glyph: ""
        property string label: ""
        property bool on: false
        signal clicked()
        height: 58
        radius: Look.sq ? 0 : (tm.pressed ? 12 : (on ? 18 : 29))
        color: on ? pal.primary : (tm.containsMouse ? pal.cardHi : pal.card)
        scale: tm.pressed ? 0.94 : 1
        Behavior on radius { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack; easing.overshoot: 1.5 } }
        Behavior on color { ColorAnimation { duration: dm.quick; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Look.golden ? Look.motionDuration(200) : 200; easing.type: Easing.OutCubic } }
        Column {
            anchors.centerIn: parent
            spacing: 5
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 20; height: 20
                MIcon { anchors.centerIn: parent; size: 18; name: tl.icon; glyph: tl.glyph; color: tl.on ? pal.inkPrimary : pal.fg
                    // a small turn and pop when it flips
                    rotation: Look.macMode || tl.on ? 0 : -8; scale: tl.on ? 1.08 : 1
                    Behavior on rotation { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack } }
                    Behavior on scale { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack; easing.overshoot: 2 } }
                    Behavior on color { ColorAnimation { duration: dm.quick } } }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; width: tl.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                text: tl.label; color: tl.on ? pal.inkPrimary : pal.fg; font.family: Fonts.main; font.pixelSize: 10; font.weight: Font.Medium
                Behavior on color { ColorAnimation { duration: dm.quick } } }
        }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); tl.clicked() } }
    }
    // a shortcut: an app's icon (or a symbol on a soft shape) over its name
    component Shortcut: Item {
        id: sc
        property string app: ""           // an icon name of an app
        property var keys: []
        property string icon: ""          // else a symbol
        property string glyph: ""
        property string label: ""
        signal clicked()
        height: 72
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (18); color: scm.containsMouse ? (Look.macMode ? Look.macHover : pal.card) : "transparent"
            Behavior on color { ColorAnimation { duration: dm.quick } } }
        Blob {
            visible: sc.app === ""
            anchors.horizontalCenter: parent.horizontalCenter; y: 8
            width: 38; height: 38; kind: Look.macMode ? "circle" : "cookie"
            color: Look.macMode ? pal.card : scm.containsMouse ? pal.primary : pal.container
            rotation: !Look.macMode && scm.containsMouse ? 30 : 0
            Behavior on rotation { NumberAnimation { duration: Look.golden ? Look.motionDuration(520) : 520; easing.type: Easing.OutBack } }
            MIcon { anchors.centerIn: parent; rotation: -parent.rotation; size: 18; name: sc.icon; glyph: sc.glyph
                color: Look.macMode ? Look.macInk : scm.containsMouse ? pal.inkPrimary : pal.inkContainer }
        }
        Text { anchors.horizontalCenter: parent.horizontalCenter; y: 52; width: parent.width - 4; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
            text: sc.label; color: pal.fg; font.family: Fonts.main; font.pixelSize: 11 }
        MouseArea { id: scm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); sc.clicked() } }
    }
    Item {
        id: win
        anchors.fill: parent
        // a click anywhere else closes it
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: dm.dismiss() }
        Item { focus: dm.shown; Keys.onEscapePressed: dm.dismiss() }

        Shadow { x: card.x; y: card.y; width: card.width; height: card.height; radius: Look.sq ? 0 : (card.radius); opacity: card.opacity * (Look.golden ? Look.glassOpacity : 1)
            on: Look.shadows && Look.shadowPanels; size: Look.shadowSize; strength: Look.shadowStrength }
        Rectangle {
            id: card
            ShellGlass { id: surfaceGlass; dark: Look.macMode ? !Look.macLight : !Look.golden || !pal.light; materialRole: "menu" }
            Frame { }      // V4.98 Minimal mode
            readonly property real w: 316
            readonly property real fullH: col.implicitHeight + 24
            // it opens where you clicked, and always stays on the screen; near the bottom it opens upwards
            readonly property real baseY: Math.max(10, Math.min(win.height - fullH - 10, dm.py + 4))
            readonly property bool up: baseY < dm.py - 20
            width: w
            // it unfolds from the edge next to the pointer
            height: 64 + (fullH - 64) * dm.unfold
            x: Math.max(10, Math.min(win.width - width - 10, dm.px + 4))
            y: up ? baseY + fullH - height : baseY
            clip: true
            radius: Look.sq ? 0 : (28 + 8 * (1 - dm.unfold))
            color: pal.surface
            border.width: Look.golden && surfaceGlass.painted ? 0 : 1
            border.color: pal.line
            opacity: dm.fade
            transform: Scale {
                origin.x: Math.max(0, Math.min(card.width, dm.px - card.x)); origin.y: card.up ? card.height : 0
                xScale: 0.88 + 0.12 * dm.spring; yScale: 0.92 + 0.08 * dm.spring
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }     // clicks inside do not close it

            Column {
                id: col
                x: 12; y: 12; width: parent.width - 24
                spacing: 8

                // ---- header: the wallpapers, and All
                Item {
                    visible: dm.wallsOn
                    width: parent.width; height: 28
                    opacity: dm.stg(0); transform: Translate { y: (1 - dm.stg(0)) * -10 }
                    Column { x: 6; anchors.verticalCenter: parent.verticalCenter
                        Text { text: Tr.t("Wallpapers"); color: pal.fg; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
                    }
                    Rectangle {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: allRow.implicitWidth + 20; height: 28
                        radius: Look.sq ? 0 : (allM.pressed ? 10 : 16)
                        color: Look.macMode ? (allM.containsMouse ? pal.cardHi : pal.card) : allM.containsMouse ? pal.primary : pal.container
                        Behavior on color { ColorAnimation { duration: dm.quick } }
                        Behavior on radius { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack } }
                        Row { id: allRow; anchors.centerIn: parent; spacing: 4
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Tr.t("All"); color: Look.macMode ? Look.macInk : allM.containsMouse ? pal.inkPrimary : pal.inkContainer
                                font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                            MIcon { anchors.verticalCenter: parent.verticalCenter; size: 16; name: "arrow_forward"; glyph: ""; color: Look.macMode ? Look.macInk : allM.containsMouse ? pal.inkPrimary : pal.inkContainer } }
                        MouseArea { id: allM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { Sfx.play("click"); dm.run("wallpaper") } }
                    }
                }
                // ---- the wallpapers: the one you have first; the wheel scrolls sideways
                ListView {
                    id: wl
                    visible: dm.wallsOn
                    width: parent.width; height: 58
                    orientation: ListView.Horizontal
                    spacing: 8
                    clip: true
                    model: dm.walls
                    boundsBehavior: Flickable.StopAtBounds
                    property real goal: 0
                    NumberAnimation { id: wlGlide; target: wl; property: "contentX"; duration: Look.golden ? Look.motionDuration(420) : 420; easing.type: Easing.OutCubic }
                    WheelHandler { onWheel: function(e) {
                        const max = Math.max(0, wl.contentWidth - wl.width)
                        wl.goal = Math.max(0, Math.min(max, (wlGlide.running ? wl.goal : wl.contentX) - (e.angleDelta.y || e.angleDelta.x) * 0.9))
                        wlGlide.stop(); wlGlide.from = wl.contentX; wlGlide.to = wl.goal; wlGlide.start()
                    } }
                    delegate: Item {
                        id: wt
                        width: 88; height: 58
                        readonly property bool cur: modelData.path === dm.current
                        readonly property real it: dm.stg(1 + Math.min(index, 4) * 0.6)
                        opacity: it
                        transform: Translate { x: (1 - wt.it) * 30 }
                        scale: tm.pressed ? 0.93 : 1
                        Behavior on scale { NumberAnimation { duration: Look.golden ? Look.motionDuration(220) : 220; easing.type: Easing.OutCubic } }
                        Item {
                            anchors.fill: parent
                            anchors.margins: wt.cur ? 4 : 0
                            Behavior on anchors.margins { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack } }
                            RoundImage { anchors.fill: parent; source: modelData.thumb ? modelData.thumb : ""; cornerRadius: wt.cur ? 14 : 18 }
                            // a soft state layer while the pointer is on it
                            Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (wt.cur ? 14 : 18); color: "white"; opacity: tm.containsMouse && !wt.cur ? 0.12 : 0
                                Behavior on opacity { NumberAnimation { duration: dm.quick } } }
                        }
                        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (18); color: "transparent"; border.width: 2.5; border.color: pal.primary
                            opacity: wt.cur ? 1 : 0; Behavior on opacity { NumberAnimation { duration: dm.quick } } }
                        // the one you have: a check that pops in
                        Rectangle {
                            x: parent.width - width - 8; y: 8; width: 20; height: 20; radius: Look.sq ? 0 : (10); color: pal.primary
                            scale: wt.cur ? 1 : 0
                            Behavior on scale { NumberAnimation { duration: dm.shape; easing.type: Easing.OutBack; easing.overshoot: 2 } }
                            MIcon { anchors.centerIn: parent; size: 13; name: "check"; glyph: ""; color: pal.inkPrimary }
                        }
                        Rectangle { visible: modelData.live === true; x: 8; y: parent.height - 24; width: 34; height: 16; radius: Look.sq ? 0 : (8); color: Qt.rgba(0, 0, 0, 0.55)
                            Text { anchors.centerIn: parent; text: "LIVE"; color: "white"; font.family: Fonts.main; font.pixelSize: 8; font.weight: Font.Bold } }
                        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); dm.setWall(modelData.path) } }
                    }
                    Text { visible: dm.walls.length === 0; anchors.centerIn: parent; text: Tr.t("No wallpapers yet"); color: pal.dim; font.family: Fonts.main; font.pixelSize: 12 }
                }

                // ---- quick switches
                Grid {
                    id: tiles
                    width: parent.width
                    columns: 5
                    spacing: 6
                    readonly property real tw: (width - 4 * spacing) / 5
                    Tile { width: tiles.tw; icon: "shuffle"; glyph: ""; label: Tr.t("Next")
                        opacity: dm.stg(2); transform: Translate { y: (1 - dm.stg(2)) * 22 }
                        onClicked: dm.backend.command(["next"]) }
                    Tile { width: tiles.tw; icon: "videocam"; glyph: ""; label: Tr.t("Record"); on: ConfigBackend.recording
                        opacity: dm.stg(2.4); transform: Translate { y: (1 - dm.stg(2.4)) * 22 }
                        onClicked: dm.run("record") }
                    Tile { width: tiles.tw; icon: "do_not_disturb_on"; glyph: ""; label: Tr.t("Silence"); on: ConfigBackend.ccConfig.dnd === true
                        opacity: dm.stg(2.8); transform: Translate { y: (1 - dm.stg(2.8)) * 22 }
                        onClicked: ConfigBackend.setDnd(!ConfigBackend.ccConfig.dnd) }
                    Tile { width: tiles.tw; icon: "sports_esports"; glyph: ""; label: Tr.t("Gaming"); on: ConfigBackend.gaming
                        opacity: dm.stg(3.2); transform: Translate { y: (1 - dm.stg(3.2)) * 22 }
                        onClicked: ConfigBackend.gaming = !ConfigBackend.gaming }
                    Tile { width: tiles.tw; icon: "lock"; glyph: ""; label: Tr.t("Lock")
                        opacity: dm.stg(3.6); transform: Translate { y: (1 - dm.stg(3.6)) * 22 }
                        onClicked: dm.run("lock") }
                }
                // ---- shortcuts
                Text { x: 6; text: Tr.t("Shortcuts"); color: pal.dim; font.family: Fonts.main; font.pixelSize: 11; font.weight: Font.DemiBold
                    opacity: dm.stg(4) }
                Grid {
                    id: shorts
                    width: parent.width
                    columns: 4
                    spacing: 2
                    readonly property real cw: (width - 3 * spacing) / 4
                    Repeater {
                        model: [
                            { i: "folder", g: 0xF024B, n: "Files", c: "files" },
                            { i: "terminal", g: 0xF018D, n: "Terminal", c: "terminal" },
                            { i: "sports_esports", g: 0xF0297, n: "Game bar", c: "gaming" },
                            { i: "rule", g: 0xF0645, n: "Rules", c: "rules" },
                            { i: "videocam", g: 0xF0567, n: "Recorder", c: "recorder" },
                            { i: "screenshot_region", g: 0xF0E51, n: "Screenshot", c: "snip" },
                            { i: "widgets", g: 0xF072C, n: "Widgets", c: "widgets" },
                            { i: "settings", g: 0xF0493, n: "Settings", c: "settings" }
                        ]
                        delegate: Shortcut {
                            required property var modelData
                            required property int index
                            width: shorts.cw
                            icon: modelData.i || ""; glyph: modelData.g ? String.fromCodePoint(modelData.g) : ""
                            label: Tr.t(modelData.n)
                            opacity: dm.stg(4.4 + index * 0.35); transform: Translate { y: (1 - dm.stg(4.4 + index * 0.35)) * 20 }
                            onClicked: dm.run(modelData.c)
                        }
                    }
                }
            }
        }
    }
}
