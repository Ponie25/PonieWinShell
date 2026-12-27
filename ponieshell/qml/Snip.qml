import QtQuick
import PonieShell.Backend 1.0

// PonieShadowShell f311fd2. Screen and file operations are handled by CaptureBackend.
Window {
    id: sn
    signal finished()
    onVisibleChanged: if (!visible && !open) Qt.callLater(finished)
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    readonly property var bounds: CaptureBackend.geometry()
    x: bounds.x; y: bounds.y; width: bounds.width; height: bounds.height
    onClosing: function(event) { open = false; t = 0 }
    property bool open: false
    property string pic: ""
    property real dpr: 1
    property string mode: "region"           // region | window | screen | color
    property bool canEdit: false
    property bool busy: false

    // the selection, in logical pixels of this screen
    property real sx: 0
    property real sy: 0
    property real sw: 0
    property real sh: 0
    readonly property bool hasSel: sw >= 4 && sh >= 4
    // what is drawn (glides when it jumps to a window or the whole screen, follows the mouse when you drag)
    property bool glide: false
    property real ax: sx
    property real ay: sy
    property real aw: sw
    property real ah: sh
    Behavior on ax { enabled: sn.glide && Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutCubic } }
    Behavior on ay { enabled: sn.glide && Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutCubic } }
    Behavior on aw { enabled: sn.glide && Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutCubic } }
    Behavior on ah { enabled: sn.glide && Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutCubic } }

    // the windows on this screen (Hyprland), front ones first
    property var wins: []
    property int hoverWin: -1
    // the pointer (for the loupe)
    property real mx: -1
    property real my: -1
    property bool dragging: false

    property real t: 0
    Behavior on t { NumberAnimation { duration: Look.motionDuration(sn.open ? 320 : 160); easing.type: Easing.OutCubic } }

    visible: open || t > 0.01
    // Keep the overlay composited by DWM. An opaque screen-sized window
    // can engage fullscreen VRR while the pointer moves. The shot fills it.
    color: "transparent"
    NPal { id: pal; backgroundTone: surfaceGlass.backgroundTone; theme: "shell"; alpha: 0.94 }
    function showShot(source) {
        CaptureBackend.prepareOverlay(sn)
        pic = source
        dpr = bounds.dpr
        wins = CaptureBackend.windows()
        canEdit = true
        open = true
        t = 1
        requestActivate()
        focusT.restart()
    }
    Timer { id: focusT; interval: 30; onTriggered: keys.forceActiveFocus() }
    Component.onDestruction: CaptureBackend.release()
    function setSel(x, y, w, h) { sx = x; sy = y; sw = w; sh = h; ax = x; ay = y; aw = w; ah = h }
    function pickScreen() { glide = true; setSel(0, 0, width, height) }
    function hoverAt(x, y) {
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i]
            if (x >= w.x && x < w.x + w.w && y >= w.y && y < w.y + w.h) {
                if (hoverWin !== i) {
                    hoverWin = i; glide = true
                    const cx = Math.max(0, w.x), cy = Math.max(0, w.y)
                    setSel(cx, cy, Math.min(width, w.x + w.w) - cx, Math.min(height, w.y + w.h) - cy)
                }
                return
            }
        }
        hoverWin = -1
        glide = true; setSel(0, 0, 0, 0)
    }
    function setMode(m) {
        mode = m
        Sfx.play("click")
        if (m === "screen") pickScreen()
        else if (m === "window") { hoverWin = -1; hoverAt(mx, my) }
        else { glide = true; setSel(0, 0, 0, 0) }
    }
    function cancel() {
        open = false; t = 0; busy = false
    }
    function pickColor() {
        if (busy || mx < 0 || my < 0) return
        busy = true
        Sfx.play("select")
        CaptureBackend.crop("color", Math.floor(mx * dpr), Math.floor(my * dpr), 1, 1)
        cancel()
    }
    function finish(what) {
        if (busy || !hasSel) return
        busy = true
        Sfx.play("select")
        const pw = Math.max(1, Math.round(sw * dpr)), ph = Math.max(1, Math.round(sh * dpr))
        CaptureBackend.crop(what, Math.round(sx * dpr), Math.round(sy * dpr), pw, ph)
        cancel()
    }
    // ---------------- the frozen screen ----------------
    Image {
        id: frozen
        anchors.fill: parent
        source: sn.pic
        // Each capture has a unique URL, shared with the loupe (f311fd2).
        asynchronous: false
        smooth: true
        opacity: sn.t > 0 ? 1 : 0
    }

    // dim around the selection (all of it when nothing is chosen)
    readonly property color scrim: Qt.rgba(0, 0, 0, 0.52 * t)
    Rectangle { x: 0; y: 0; width: parent.width; height: sn.hasSel ? sn.ay : parent.height; color: sn.scrim }
    Rectangle { visible: sn.hasSel; x: 0; y: sn.ay + sn.ah; width: parent.width; height: Math.max(0, parent.height - sn.ay - sn.ah); color: sn.scrim }
    Rectangle { visible: sn.hasSel; x: 0; y: sn.ay; width: sn.ax; height: sn.ah; color: sn.scrim }
    Rectangle { visible: sn.hasSel; x: sn.ax + sn.aw; y: sn.ay; width: Math.max(0, parent.width - sn.ax - sn.aw); height: sn.ah; color: sn.scrim }

    // ---------------- the mouse ----------------
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: sn.mode === "region" ? (inside(mouseX, mouseY) && !sn.dragging ? Qt.SizeAllCursor : Qt.CrossCursor) : (sn.mode === "color" ? Qt.CrossCursor : Qt.PointingHandCursor)
        property string op: ""          // new | move | tl | tr | bl | br
        property real px: 0
        property real py: 0
        property var start: null
        function inside(x, y) { return sn.hasSel && x >= sn.sx && x <= sn.sx + sn.sw && y >= sn.sy && y <= sn.sy + sn.sh }
        function corner(x, y) {
            if (!sn.hasSel) return ""
            const r = 18
            const L = Math.abs(x - sn.sx) < r, R = Math.abs(x - sn.sx - sn.sw) < r
            const T = Math.abs(y - sn.sy) < r, B = Math.abs(y - sn.sy - sn.sh) < r
            return T && L ? "tl" : T && R ? "tr" : B && L ? "bl" : B && R ? "br" : ""
        }
        onPositionChanged: function(m) {
            sn.mx = m.x; sn.my = m.y
            if (sn.mode === "window" && !pressed) { sn.hoverAt(m.x, m.y); return }
            if (sn.mode !== "region" || !pressed) return
            const dx = m.x - px, dy = m.y - py
            const s = start
            if (op === "new") {
                sn.setSel(Math.min(px, m.x), Math.min(py, m.y), Math.abs(dx), Math.abs(dy))
            } else if (op === "move") {
                sn.setSel(Math.max(0, Math.min(sn.width - s.w, s.x + dx)), Math.max(0, Math.min(sn.height - s.h, s.y + dy)), s.w, s.h)
            } else {
                let x1 = s.x, y1 = s.y, x2 = s.x + s.w, y2 = s.y + s.h
                if (op[1] === "l") x1 += dx; else x2 += dx
                if (op[0] === "t") y1 += dy; else y2 += dy
                sn.setSel(Math.min(x1, x2), Math.min(y1, y2), Math.abs(x2 - x1), Math.abs(y2 - y1))
            }
        }
        onPressed: function(m) {
            if (m.button === Qt.RightButton) { if (sn.hasSel && sn.mode === "region") { sn.glide = true; sn.setSel(0, 0, 0, 0) } else sn.cancel(); return }
            sn.mx = m.x; sn.my = m.y
            if (sn.mode === "color") { sn.pickColor(); return }
            if (sn.mode !== "region") return
            sn.glide = false
            px = m.x; py = m.y
            start = { x: sn.sx, y: sn.sy, w: sn.sw, h: sn.sh }
            const c = corner(m.x, m.y)
            op = c !== "" ? c : (inside(m.x, m.y) ? "move" : "new")
            if (op === "new") sn.setSel(m.x, m.y, 0, 0)
            sn.dragging = true
        }
        onReleased: function(m) {
            sn.dragging = false
            if (m.button !== Qt.LeftButton) return
            if (sn.mode === "window" && sn.hasSel) sn.finish("save")
            else if (sn.mode === "screen") sn.finish("save")
        }
        onDoubleClicked: function(m) { if (sn.mode === "region" && inside(m.x, m.y)) sn.finish("save") }
    }

    // ---------------- the selection ----------------
    Item {
        visible: sn.hasSel || sn.aw > 2
        x: sn.ax; y: sn.ay; width: sn.aw; height: sn.ah
        opacity: sn.t
        Rectangle {
            anchors.fill: parent; anchors.margins: -2
            color: "transparent"; radius: Look.sq ? 0 : (3)
            border.width: 2; border.color: pal.primary
        }
        // corner handles (region): a ring in your key color
        Repeater {
            model: sn.mode === "region" && !sn.busy ? 4 : 0
            delegate: Rectangle {
                width: 14; height: 14; radius: Look.sq ? 0 : (7)
                x: (index % 2 === 0 ? 0 : sn.aw) - 7
                y: (index < 2 ? 0 : sn.ah) - 7
                color: pal.primary
                border.width: 3; border.color: pal.inkPrimary
            }
        }
        // its size, in real pixels (above it; inside when there is no room)
        Rectangle {
            id: sizePill
            visible: sn.hasSel
            readonly property bool above: sn.ay > 44
            x: Math.max(-sn.ax, Math.min(0, sn.width - sn.ax - width))
            y: above ? -height - 10 : 10
            width: sizeRow.implicitWidth + 24; height: 30; radius: Look.sq ? 0 : (15)
            color: pal.surface
            Row {
                id: sizeRow
                anchors.centerIn: parent
                spacing: 8
                Text { anchors.verticalCenter: parent.verticalCenter; visible: sn.mode === "window" && sn.hoverWin >= 0 && sn.wins[sn.hoverWin]
                    text: visible ? sn.wins[sn.hoverWin].app : ""; color: pal.primary; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                Text { anchors.verticalCenter: parent.verticalCenter
                    text: Math.round(sn.sw * sn.dpr) + " × " + Math.round(sn.sh * sn.dpr)
                    color: pal.fg; font.family: Fonts.numbers; font.pixelSize: 12; font.weight: Font.Medium }
            }
        }
    }

    // ---------------- the loupe (while you drag a box) ----------------
    Item {
        id: loupe
        readonly property real size: 132
        readonly property real zoom: 6
        visible: sn.mx >= 0 && (sn.mode === "color" || (sn.dragging && sn.mode === "region"))
        x: Math.min(sn.width - size - 16, sn.mx + 24)
        y: sn.my + 24 + size > sn.height ? sn.my - size - 24 : sn.my + 24
        width: size; height: size
        // the few pixels around the pointer: the frozen picture again (the same texture, nothing is loaded twice),
        // drawn six times bigger and cut to the frame. Plain clipping, which every graphics driver does the same way
        // (V4.75 used a shader mask here, which could come out empty)
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (12); color: "black" }
        Item {
            anchors.fill: parent; anchors.margins: 3
            clip: true
            Image {
                source: frozen.source
                smooth: false
                width: sn.width * loupe.zoom; height: sn.height * loupe.zoom
                x: parent.width / 2 - (sn.mx + 0.5) * loupe.zoom
                y: parent.height / 2 - (sn.my + 0.5) * loupe.zoom
            }
        }
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (12); color: "transparent"; border.width: 3; border.color: pal.primary }
        // the pixel under the pointer
        Rectangle { anchors.centerIn: parent; width: loupe.zoom + 4; height: loupe.zoom + 4; color: "transparent"; border.width: 2; border.color: "white" }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.bottom; anchors.topMargin: 8
            width: posT.implicitWidth + 18; height: 24; radius: Look.sq ? 0 : (12); color: pal.surface
            Text { id: posT; anchors.centerIn: parent; text: Math.round(sn.mx * sn.dpr) + ", " + Math.round(sn.my * sn.dpr)
                color: pal.fg; font.family: Fonts.numbers; font.pixelSize: 11 }
        }
    }

    // ---------------- the toolbar ----------------
    component ModeBtn: Rectangle {
        id: mb
        property string m: ""
        property string label: ""
        property string icon: ""
        property string glyph: ""
        readonly property bool on: sn.mode === m
        enabled: sn.wins.length > 0 || m !== "window"
        opacity: enabled ? 1 : 0.35
        height: 44; radius: Look.sq ? 0 : (22)
        width: on ? mbRow.implicitWidth + 32 : 48
        Behavior on width { NumberAnimation { duration: Look.motionDuration(240); easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
        color: on ? pal.container : (mbM.containsMouse ? pal.cardHi : "transparent")
        Behavior on color { ColorAnimation { duration: Look.motionDuration(160) } }
        clip: true
        Row {
            id: mbRow
            anchors.centerIn: parent
            spacing: 8
            MIcon { anchors.verticalCenter: parent.verticalCenter; size: 20; name: mb.icon; glyph: mb.glyph; color: mb.on ? pal.inkContainer : pal.fg }
            Text { anchors.verticalCenter: parent.verticalCenter; visible: mb.on; text: mb.label; color: pal.inkContainer
                font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
        }
        MouseArea { id: mbM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sn.setMode(mb.m) }
    }
    component IconBtn: Rectangle {
        id: ib
        property string icon: ""
        property string glyph: ""
        property string tip: ""
        property bool on: false               // a switch that is on (sound, microphone)
        signal clicked()
        width: 44; height: 44; radius: Look.sq ? 0 : (on ? 14 : 22)
        Behavior on radius { NumberAnimation { duration: Look.motionDuration(200); easing.type: Easing.OutCubic } }
        color: on ? (ibM.containsMouse ? Qt.lighter(pal.container, 1.15) : pal.container) : (ibM.containsMouse ? pal.cardHi : "transparent")
        Behavior on color { ColorAnimation { duration: Look.motionDuration(160) } }
        MIcon { anchors.centerIn: parent; size: 20; name: ib.icon; glyph: ib.glyph; color: ib.on ? pal.inkContainer : pal.fg }
        MouseArea { id: ibM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
        Rectangle {
            visible: ibM.containsMouse && ib.tip !== ""
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.top; anchors.bottomMargin: 10
            width: tipT.implicitWidth + 18; height: 26; radius: Look.sq ? 0 : (8); color: pal.fg
            Text { id: tipT; anchors.centerIn: parent; text: ib.tip; color: pal.surface; font.family: Fonts.main; font.pixelSize: 12 }
        }
    }

    Shadow { anchors.fill: bar; radius: Look.sq ? 0 : (bar.radius); opacity: bar.opacity; on: Look.shadows }
    Rectangle {
        id: bar
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 36 + (1 - sn.t) * 40
        opacity: sn.t
        ShellGlass { id: surfaceGlass; sampleInk: Look.golden; dark: !Look.golden || !pal.light }
        width: barRow.implicitWidth + 16; height: 60; radius: Look.sq ? 0 : (30)
        color: pal.surface
        border.width: Look.golden && surfaceGlass.painted ? 0 : 1; border.color: pal.line
        // over the selection: it moves up out of the way
        Behavior on width { NumberAnimation { duration: Look.motionDuration(240); easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }     // clicks on the bar never start a box
        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: 4
            Row {
                spacing: 2
                anchors.verticalCenter: parent.verticalCenter
                ModeBtn { m: "region"; label: Tr.t("Region"); icon: "crop_free"; glyph: String.fromCodePoint(0xF0489) }
                ModeBtn { m: "window"; label: Tr.t("Window"); icon: "select_window"; glyph: String.fromCodePoint(0xF05AF) }
                ModeBtn { m: "screen"; label: Tr.t("Screen"); icon: "fullscreen"; glyph: String.fromCodePoint(0xF0379) }
                ModeBtn { m: "color"; label: Tr.t("Color"); icon: "colorize"; glyph: String.fromCodePoint(0xF020A) }
            }
            Rectangle { width: 1; height: 28; color: pal.line; anchors.verticalCenter: parent.verticalCenter }
            IconBtn { anchors.verticalCenter: parent.verticalCenter; visible: sn.mode !== "color"; icon: "content_copy"; glyph: String.fromCodePoint(0xF018F); tip: Tr.t("Copy") + "  Ctrl+C"; onClicked: sn.finish("copy") }
            IconBtn { anchors.verticalCenter: parent.verticalCenter; visible: sn.mode !== "color"; icon: "image_search"; glyph: String.fromCodePoint(0xF0349); tip: Tr.t("Search with the picture") + "  G"; onClicked: sn.finish("search") }
            IconBtn { anchors.verticalCenter: parent.verticalCenter; visible: sn.mode !== "color"; icon: "push_pin"; glyph: String.fromCodePoint(0xF0403); tip: Tr.t("Pin it on the screen") + "  P"; onClicked: sn.finish("pin") }
            IconBtn { anchors.verticalCenter: parent.verticalCenter; visible: sn.canEdit; icon: "edit"; glyph: String.fromCodePoint(0xF03EB); tip: Tr.t("Edit") + "  E"; onClicked: sn.finish("edit") }
            // the main action: a filled pill in your key color
            Rectangle {
                id: shoot
                anchors.verticalCenter: parent.verticalCenter
                height: 44; radius: Look.sq ? 0 : (22)
                width: shootRow.implicitWidth + 36
                opacity: sn.hasSel ? 1 : 0.4
                readonly property color base: pal.primary
                visible: sn.mode !== "color"
                color: shootM.pressed ? Qt.darker(base, 1.12) : (shootM.containsMouse ? Qt.lighter(base, 1.06) : base)
                scale: shootM.pressed ? 0.96 : 1
                Behavior on scale { NumberAnimation { duration: Look.motionDuration(120) } }
                Row {
                    id: shootRow
                    anchors.centerIn: parent
                    spacing: 8
                    MIcon { anchors.verticalCenter: parent.verticalCenter; size: 20; name: "photo_camera"
                        glyph: String.fromCodePoint(0xF0100); color: pal.inkPrimary }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: Tr.t("Save"); color: pal.inkPrimary
                        font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
                }
                MouseArea { id: shootM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sn.finish("save") }
            }
            IconBtn { anchors.verticalCenter: parent.verticalCenter; icon: "close"; glyph: String.fromCodePoint(0xF0156); tip: Tr.t("Cancel") + "  Esc"; onClicked: sn.cancel() }
        }
    }
    Text {
        anchors.horizontalCenter: bar.horizontalCenter
        anchors.top: bar.bottom; anchors.topMargin: 8
        opacity: 0.85 * sn.t
        text: sn.mode === "region" ? Tr.t("Drag to choose · Enter saves · Ctrl+C copies · Esc cancels")
            : sn.mode === "window" ? Tr.t("Click a window to save it · Esc cancels")
            : sn.mode === "color" ? Tr.t("Click a pixel to copy its color · Esc cancels")
            : Tr.t("Click or Enter saves the whole screen · Esc cancels")
        color: "white"; style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.5)
        font.family: Fonts.main; font.pixelSize: 12
    }

    // ---------------- keys ----------------
    Item {
        id: keys
        focus: true
        Keys.onPressed: function(e) {
            const k = e.key
            if (k === Qt.Key_Escape) sn.cancel()
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) sn.finish("save")
            else if (k === Qt.Key_C && (e.modifiers & Qt.ControlModifier)) { sn.finish("copy") }
            else if (k === Qt.Key_E && sn.canEdit) sn.finish("edit")
            else if (k === Qt.Key_G) sn.finish("search")
            else if (k === Qt.Key_P) sn.finish("pin")
            else if (k === Qt.Key_4 || k === Qt.Key_C) sn.setMode("color")
            else if (k === Qt.Key_1 || k === Qt.Key_R) sn.setMode("region")
            else if (k === Qt.Key_2 || k === Qt.Key_W) sn.setMode("window")
            else if (k === Qt.Key_3 || k === Qt.Key_S || k === Qt.Key_F) sn.setMode("screen")
            else if (k === Qt.Key_A && (e.modifiers & Qt.ControlModifier)) sn.setMode("screen")
            else return
            e.accepted = true
        }
    }
}
