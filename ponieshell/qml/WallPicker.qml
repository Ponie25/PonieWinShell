import PonieShell.Backend 1.0
import QtQuick.Window
import QtQuick
import QtQuick.Effects

// PonieShadowShell f311fd2, quickshell/rice-desktop/WallPicker.qml.
// Qt's tool window and Wallpapers replace the Wayland surface and rice-walls processes.
Window {
    required property var host
    readonly property var backend: ConfigBackend.wallpapers
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    title: "PonieShell Wallpaper"
    x: host.screenX; y: host.screenY
    width: host.screenW; height: host.screenH
    function activatePanel() { if (open) { raise(); requestActivate() } }
    // A new Windows tool surface can lose activation while its first frame is mapped.
    onActiveChanged: if (!active && open && t === 1) open = false
    onClosing: open = false
    id: wp
    property bool open: false
    property real t: 0
    Behavior on t {
        id: reveal
        enabled: Look.motionEnabled
        NumberAnimation {
            // openChanged can run before bindings to open have updated on a cached panel.
            duration: Look.motionDuration(reveal.targetValue === 1 ? (Look.lite ? 320 : 620) : 220)
            easing.type: Easing.Linear
        }
    }
    function ease(p) { return 1 - Math.pow(1 - Math.max(0, Math.min(1, p)), 4) }
    function clamp01(p) { return Math.max(0, Math.min(1, p)) }
    readonly property real et: Look.liquid ? Look.settle(t) : ease(t)
    onOpenChanged: {
        t = open ? 1 : 0
        if (open) {
            query = ""; search.text = ""; kind = "all"; centered = false
            const prefs = backend.pickerPrefs()
            view = prefs.view === "coverflow" ? "coverflow" : "carousel"
            favs = prefs.favs.filter(x => typeof x === "string")
            backend.refresh()
            focusT.restart()
            Qt.callLater(activatePanel)
        }
    }
    NPal { id: pal; theme: "shell"; alpha: 0.94 }

    visible: open || (t > 0.01 && !closeT.done)
    // if the closing animation ever stalls (the compositor sent no frames for a moment), it still goes away
    PanelCloseTimer { id: closeT; panelOpen: open }
    color: "transparent"
    // ---------- the wallpapers ----------
    property var all: []
    property string listText: ""
    property string current: ""
    property int dirs: 1
    property bool loaded: false
    property string query: ""
    property string kind: "all"                       // all | pics | favs
    // V6.55: the view, and your favourites (paths)
    property string view: "carousel"                  // carousel | coverflow
    readonly property bool flow: view === "coverflow"
    property var favs: []
    function isFav(path) { return favs.indexOf(path) >= 0 }
    function keep(file, text) { return backend.command([file, text]) }
    function toggleFav(path) {
        if (!path) return
        favs = isFav(path) ? favs.filter(function(x) { return x !== path }) : favs.concat([path])
        keep("walls-favs.json", JSON.stringify(favs))
        Sfx.play("click")
        starPop.restart()
    }
    function setView(v) { view = v; keep("walls-view", v); go(sel, true) }

    readonly property var shown: {
        const q = query.toLowerCase()
        return all.filter(function(w) {
            if (wp.kind === "pics" && w.live === true) return false

            if (wp.kind === "favs" && wp.favs.indexOf(w.path) < 0) return false
            return q === "" || w.name.toLowerCase().indexOf(q) >= 0
        })
    }
    property int sel: 0
    // where the carousel is (it glides to `sel`); `snap` puts it there at once (opening, a new search)
    property real pos: 0
    property bool snap: true
    Behavior on pos { enabled: Look.motionEnabled && !wp.snap; NumberAnimation { duration: Look.motionDuration(Look.lite ? 220 : 460); easing.type: Easing.OutQuint } }
    function go(i, now) {
        if (shown.length === 0) { sel = 0; return }
        sel = Math.max(0, Math.min(shown.length - 1, i))
        snap = !!now; pos = sel; snap = false
    }
    property bool centered: false
    function center() {
        for (let i = 0; i < shown.length; i++) if (shown[i].path === current) { go(i, true); return }
        go(0, true)
    }
    onShownChanged: { if (centered) go(Math.min(sel, shown.length - 1), true) }
    onQueryChanged: if (open) { go(0, true); ftA.restart() }
    onKindChanged: if (open) { centered = false; center(); centered = true; ftA.restart() }
    // the list changed (you typed, another chip): the cards come in again
    property real ft: 1
    NumberAnimation { id: ftA; target: wp; property: "ft"; from: 0; to: 1; duration: Look.lite ? 260 : 480; easing.type: Easing.Linear }

    Connections {
        target: wp.backend
        function onPickerEnabledChanged() { if (!wp.backend.pickerEnabled) wp.open = false }
        function onChanged() { if (wp.open) wp.backend.refresh() }
        function onListed(result) {
            if (!wp.open) return
            const text = JSON.stringify(result)
            if (text !== wp.listText) {
                wp.listText = text
                wp.all = result.walls || []; wp.current = result.current || ""; wp.dirs = (result.dirs || []).length
            }
            wp.loaded = true
            if (!wp.centered) { wp.center(); wp.centered = true }
        }
        function onApplied(ok) { if (wp.open && !ok) wp.backend.refresh() }
    }
    readonly property bool missing: all.some(w => !w.thumb || w.thumb === w.url)
    Timer { interval: 3000; running: wp.open && wp.missing; repeat: true; onTriggered: wp.backend.refresh() }
    function apply(path) {
        if (!backend.command(["set", path])) return
        current = path
        Sfx.play("click")
        pulse.restart()
    }
    function shuffle() { if (shown.length > 1) { let i = sel; while (i === sel) i = Math.floor(Math.random() * shown.length); go(i); apply(shown[i].path) } }
    Timer { id: focusT; interval: 60; onTriggered: search.forceActiveFocus() }
    // the wheel: one wallpaper per notch; a touchpad adds up until it is one
    property real wheelAcc: 0
    function wheel(dx) {
        wheelAcc += dx
        while (Math.abs(wheelAcc) >= 120) { const s = wheelAcc > 0 ? 1 : -1; go(sel + s); wheelAcc -= 120 * s }
    }

    // ---------- the scrim: a click outside closes ----------
    Rectangle {
        anchors.fill: parent
        color: Look.macMode ? Qt.alpha(Look.macSurface, 0.5 * wp.et) : Qt.rgba(0, 0, 0, 0.5 * wp.et)
        MouseArea { anchors.fill: parent; onClicked: wp.open = false
            onWheel: function(e) { wp.wheel(-(e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x)) } }
    }

    // ---------- the carousel ----------
    // hero card H wide; the next ones L1, then thin strips S (all as tall as the hero, a little shorter farther out)
    readonly property real carH: Math.min(height * 0.5, 470)
    readonly property real heroW: Math.min(width * 0.5, carH * 1.62)
    readonly property real l1W: heroW * 0.36
    readonly property real stripW: Math.max(40, heroW * 0.12)
    readonly property real gap: 10
    readonly property int reach: 7                       // cards on each side of the focus
    // the middle of the card `a` places from the focus, and its width (between whole places: in between)
    function anchorC(a) {
        if (a <= 0) return 0
        const c1 = heroW / 2 + gap + l1W / 2
        if (a <= 1) return c1
        return c1 + l1W / 2 + gap + stripW / 2 + (a - 2) * (stripW + gap)
    }
    function anchorW(a) { return a <= 0 ? heroW : (a <= 1 ? l1W : stripW) }
    function lerp(f, a, b) { return a + (b - a) * f }
    // Coverflow (V6.55): every card as big, the side ones turned toward the middle and stacked close together
    readonly property real cfW: Math.min(width * 0.42, carH * 1.5)
    function cfx(d) { const ad = Math.abs(d), s = d < 0 ? -1 : 1; return s * (ad <= 1 ? ad * cfW * 0.66 : cfW * 0.66 + (ad - 1) * cfW * 0.17) }
    function cx(d) { if (flow) return cfx(d); const ad = Math.abs(d), a = Math.floor(ad), f = ad - a; return (d < 0 ? -1 : 1) * lerp(f, anchorC(a), anchorC(a + 1)) }
    function cw(d) { if (flow) return cfW; const ad = Math.abs(d), a = Math.floor(ad), f = ad - a; return lerp(f, anchorW(a), anchorW(a + 1)) }
    function chh(d) { if (flow) return carH * (1 - 0.24 * Math.min(1, Math.abs(d))); return carH * (1 - 0.1 * Math.min(1, Math.abs(d)) - 0.025 * Math.max(0, Math.min(3, Math.abs(d) - 1))) }
    function ry(d) { return flow ? -Math.max(-1, Math.min(1, d)) * 44 : 0 }
    function zz(d) { return flow ? 50 - Math.abs(d) * 4 : 0 }
    // opening: the hero rises first, the others follow outwards; a new list: the same, quicker
    function cin(d) { const k = Math.min(Math.abs(d), 6); return Math.min(wp.ease((wp.t - k * 0.06) / 0.6), wp.ease((wp.ft - k * 0.05) / 0.55)) }
    readonly property int base: Math.round(pos)
    readonly property var slots: { const l = []; for (let k = -reach; k <= reach; k++) l.push(k); return l }

    Item {
        id: car
        width: parent.width; height: wp.carH
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 10
        opacity: Math.min(1, wp.et * 1.6)

        // the pictures (drawn into one layer) ...
        Item {
            id: pics
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Repeater {
                model: wp.slots
                delegate: Item {
                    id: pc
                    readonly property int idx: wp.base + modelData
                    readonly property var w: idx >= 0 && idx < wp.shown.length ? wp.shown[idx] : null
                    readonly property real d: idx - wp.pos
                    readonly property real it: wp.cin(d)
                    // (no `visible` here: inside a hidden layer source, items with their own visible were left out
                    // of the picture; an empty slot is see-through instead)
                    opacity: w !== null && Math.abs(d) <= wp.reach + 0.5 ? it * (1 - wp.clamp01((Math.abs(d) - wp.reach + 1.5) / 2)) : 0
                    width: wp.cw(d); height: wp.chh(d)
                    x: car.width / 2 + wp.cx(d) - width / 2
                    y: (car.height - height) / 2 + (1 - it) * 70
                    z: wp.zz(d)
                    transform: Rotation { origin.x: pc.width / 2; origin.y: pc.height / 2; axis.x: 0; axis.y: 1; axis.z: 0; angle: wp.ry(pc.d) }
                    Rectangle { anchors.fill: parent; color: pal.card }
                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        sourceSize.width: 640; sourceSize.height: 400
                        // the small preview; a picture without one yet is read small (never at full size)
                        source: pc.w && pc.w.thumb ? pc.w.thumb : ""
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(180) } }
                    }
                }
            }
            // the big one, sharp: the wallpaper itself (a picture), once the carousel has stopped on it
            Image {
                id: hero
                readonly property var w: wp.shown.length > 0 && wp.sel < wp.shown.length ? wp.shown[wp.sel] : null
                readonly property bool still: Math.abs(wp.pos - wp.sel) < 0.01
                width: wp.cw(wp.sel - wp.pos); height: wp.chh(wp.sel - wp.pos)
                x: (car.width - width) / 2 + wp.cx(wp.sel - wp.pos)
                y: (car.height - height) / 2 + (1 - wp.cin(0)) * 70
                z: 100
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                sourceSize.width: 1400; sourceSize.height: 900
                source: still && w && w.live !== true ? w.url : ""
                opacity: status === Image.Ready && still ? 1 : 0
                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220) } }
            }
        }
        // ... and their round shapes, all in one mask
        Item {
            id: masks
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Repeater {
                model: wp.slots
                delegate: Rectangle {
                    id: mk
                    readonly property int idx: wp.base + modelData
                    readonly property real d: idx - wp.pos
                    readonly property real it: wp.cin(d)
                    opacity: idx >= 0 && idx < wp.shown.length && Math.abs(d) <= wp.reach + 0.5 ? 1 : 0
                    width: wp.cw(d); height: wp.chh(d)
                    x: car.width / 2 + wp.cx(d) - width / 2
                    y: (car.height - height) / 2 + (1 - it) * 70
                    z: wp.zz(d)
                    transform: Rotation { origin.x: mk.width / 2; origin.y: mk.height / 2; axis.x: 0; axis.y: 1; axis.z: 0; angle: wp.ry(mk.d) }
                    radius: Look.sq ? 0 : (Math.min(width / 2, wp.lerp(Math.min(1, Math.abs(d)), 30, 22)))
                    color: "white"
                }
            }
        }
        MultiEffect {
            anchors.fill: parent
            source: pics
            maskEnabled: true
            maskSource: masks
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        // what sits on the cards: the one you have, LIVE, the name, the pointer
        Repeater {
            model: wp.slots
            delegate: Item {
                id: card
                readonly property int idx: wp.base + modelData
                readonly property var w: idx >= 0 && idx < wp.shown.length ? wp.shown[idx] : null
                readonly property real d: idx - wp.pos
                readonly property real it: wp.cin(d)
                readonly property bool focus0: idx === wp.sel
                readonly property bool cur: w !== null && w.path === wp.current
                readonly property real rad: Math.min(width / 2, wp.lerp(Math.min(1, Math.abs(d)), 30, 22))
                visible: w !== null && Math.abs(d) <= wp.reach + 0.5
                width: wp.cw(d); height: wp.chh(d)
                x: car.width / 2 + wp.cx(d) - width / 2
                y: (car.height - height) / 2 + (1 - it) * 70
                z: wp.zz(d)
                transform: Rotation { origin.x: card.width / 2; origin.y: card.height / 2; axis.x: 0; axis.y: 1; axis.z: 0; angle: wp.ry(card.d) }
                opacity: it * (1 - wp.clamp01((Math.abs(d) - wp.reach + 1.5) / 2))

                // picking it: a flash of your key color
                Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (card.rad); color: pal.primary; opacity: card.focus0 ? flashS.v : 0 }
                // a soft light while the pointer is on a card that is not in focus
                Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (card.rad); color: "white"; opacity: cm.containsMouse && !card.focus0 ? 0.1 : 0
                    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(150) } } }
                // the far ones fade into the dark
                Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (card.rad); color: "black"; opacity: 0.38 * wp.clamp01(Math.abs(card.d) - 0.6) }
                // the one you have: your key color around it
                Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (card.rad); color: "transparent"; border.width: 3; border.color: pal.primary
                    opacity: card.cur ? 1 : 0; Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } } }

                // the one you have: a check in your shape, it spins in
                Item {
                    visible: scale > 0.01 && card.width > 70
                    width: 34; height: 34; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14
                    scale: card.cur ? 1 : 0; rotation: card.cur ? 0 : -120
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(460); easing.type: Easing.OutBack; easing.overshoot: 2 } }
                    Behavior on rotation { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(460); easing.type: Easing.OutCubic } }
                    Blob { anchors.fill: parent; kind: Look.shape; color: pal.primary }
                    MIcon { anchors.centerIn: parent; size: 18; filled: true; name: "check"; glyph: ""; color: pal.inkPrimary }
                }
                // V6.55: a favourite: a star; on the big one you can click it
                Rectangle {
                    id: starB; z: 1
                    readonly property bool fav: card.w !== null && wp.isFav(card.w.path)
                    visible: card.width > 90 && (card.focus0 || fav)
                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14
                    width: 40; height: 40; radius: Look.sq ? 0 : (stM.containsMouse ? 14 : 20)
                    color: fav ? pal.primary : Look.macMode ? pal.surface : Qt.rgba(0, 0, 0, 0.5)
                    Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(200) } }
                    scale: card.focus0 ? 1 + 0.25 * starS.v : 1
                    MIcon { anchors.centerIn: parent; size: 20; filled: starB.fav; name: "star"; glyph: ""; color: starB.fav ? pal.inkPrimary : Look.macMode ? pal.fg : "white" }
                    MouseArea { id: stM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: card.focus0
                        onClicked: if (card.w) wp.toggleFav(card.w.path) }
                }
                // the name, on the big one
                Rectangle {
                    anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 14
                    width: Math.min(parent.width - 28, nmT.implicitWidth + 26); height: 30; radius: Look.sq ? 0 : (15)
                    color: Look.macMode ? pal.surface : Qt.rgba(0, 0, 0, 0.5)
                    opacity: card.focus0 && Math.abs(card.d) < 0.3 ? 1 : 0
                    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
                    Text { id: nmT; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - 26); elide: Text.ElideRight
                        text: card.w ? card.w.name : ""; color: Look.macMode ? pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
                }
                MouseArea {
                    id: cm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { if (card.focus0) { if (card.w) wp.apply(card.w.path) } else wp.go(card.idx) }
                    onWheel: function(e) { wp.wheel(-(e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x)) }
                }
            }
        }

        // nothing to show
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: wp.shown.length === 0 && wp.loaded
            opacity: wp.et
            Item { width: 72; height: 72; anchors.horizontalCenter: parent.horizontalCenter
                Blob { anchors.fill: parent; kind: Look.shape; color: pal.container }
                MIcon { anchors.centerIn: parent; size: 32; filled: true; name: wp.all.length === 0 ? "wallpaper" : "search_off"; glyph: ""; color: pal.inkContainer } }
            Text { anchors.horizontalCenter: parent.horizontalCenter
                text: wp.all.length === 0 ? Tr.t("No wallpapers yet")
                    : (wp.kind === "favs" && wp.favs.length === 0 ? Tr.t("No favourites yet: the star on a wallpaper (or Ctrl+S) keeps it here") : Tr.t("Nothing matches"))
                color: Look.macMode ? pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.Medium }
        }
        // still reading the list: three soft cards breathe
        Row {
            anchors.centerIn: parent
            spacing: wp.gap
            visible: !wp.loaded
            Repeater { model: [0.36, 1, 0.36]
                Rectangle { width: wp.heroW * modelData; height: wp.carH * (modelData === 1 ? 1 : 0.9); anchors.verticalCenter: parent.verticalCenter
                    radius: Look.sq ? 0 : (26); color: pal.card
                    SequentialAnimation on opacity { running: !wp.loaded && wp.open; loops: Animation.Infinite
                        NumberAnimation { to: 0.45; duration: 650 } NumberAnimation { to: 1; duration: 650 } } } }
        }
    }
    // picking one: a flash of your key color on the big card
    QtObject { id: flashS; property real v: 0 }
    QtObject { id: starS; property real v: 0 }
    SequentialAnimation {
        id: starPop
        NumberAnimation { target: starS; property: "v"; to: 1; duration: 120; easing.type: Easing.OutQuad }
        NumberAnimation { target: starS; property: "v"; to: 0; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
    }
    SequentialAnimation {
        id: pulse
        NumberAnimation { target: flashS; property: "v"; to: 0.42; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: flashS; property: "v"; to: 0; duration: 620; easing.type: Easing.OutCubic }
    }

    // ---------- the toolbar above: search, All / Pictures / Favourites, shuffle, close ----------
    Shadow { anchors.fill: bar; radius: Look.sq ? 0 : (bar.radius); on: Look.shadows && Look.shadowPanels; opacity: bar.opacity; size: Look.shadowSize; strength: Look.shadowStrength }
    Rectangle {
        id: bar
        ShellGlass { materialRole: "menu"; dark: !Look.macMode || !pal.light; textPanel: false }
        Frame { }      // V4.98 Minimal mode
        width: barRow.implicitWidth + 16; height: 60
        radius: Look.sq ? 0 : (30)
        anchors.horizontalCenter: parent.horizontalCenter
        y: car.y - height - 34 - (1 - wp.et) * 40
        color: pal.surface
        opacity: wp.clamp01(wp.et * 1.4)
        MouseArea { anchors.fill: parent }
        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: 8
            // search
            Rectangle {
                width: 260; height: 44; radius: Look.sq ? 0 : (22); color: pal.card
                border.width: search.activeFocus && search.text !== "" ? 2 : 0; border.color: pal.primary
                MIcon { x: 14; anchors.verticalCenter: parent.verticalCenter; size: 18; name: "search"; glyph: ""; color: pal.dim }
                TextInput {
                    id: search
                    x: 42; width: parent.width - 56; anchors.verticalCenter: parent.verticalCenter
                    color: pal.fg; font.family: Fonts.main; font.pixelSize: 14; clip: true
                    selectionColor: pal.primary; selectedTextColor: pal.inkPrimary
                    onTextChanged: wp.query = text
                    Text { visible: search.text === ""; text: Tr.t("Search wallpapers"); color: pal.dim; font: search.font }
                    Keys.onPressed: function(e) {
                        const k = e.key
                        if (k === Qt.Key_Escape) { if (search.text !== "") search.text = ""; else wp.open = false }
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (wp.shown[wp.sel]) wp.apply(wp.shown[wp.sel].path) }
                        else if (k === Qt.Key_Right || k === Qt.Key_Down) wp.go(wp.sel + 1)
                        else if (k === Qt.Key_Left || k === Qt.Key_Up) wp.go(wp.sel - 1)
                        else if (k === Qt.Key_PageDown) wp.go(wp.sel + 5)
                        else if (k === Qt.Key_PageUp) wp.go(wp.sel - 5)
                        else if (k === Qt.Key_Home && search.text === "") wp.go(0)
                        else if (k === Qt.Key_End && search.text === "") wp.go(wp.shown.length - 1)
                        else if (k === Qt.Key_S && (e.modifiers & Qt.ControlModifier)) { if (wp.shown[wp.sel]) wp.toggleFav(wp.shown[wp.sel].path) }
                        else if (k === Qt.Key_Tab) wp.kind = ({ all: "pics", pics: "favs", favs: "all" })[wp.kind] || "all"
                        else if (k === Qt.Key_Backtab) wp.kind = ({ all: "favs", favs: "pics", pics: "all" })[wp.kind] || "all"
                        else return
                        e.accepted = true
                    }
                }
            }
            // All / Pictures / Favourites: a connected button group, the chosen one is filled
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: [{ k: "all", n: Tr.t("All"), i: "apps" }, { k: "pics", n: Tr.t("Pictures"), i: "image" }, { k: "favs", n: Tr.t("Favourites"), i: "star" }]
                    delegate: Rectangle {
                        id: ch
                        readonly property bool on: wp.kind === modelData.k
                        width: chRow.implicitWidth + 28; height: 44
                        // the chosen one is a full pill, the others a softer square (Material 3 button group)
                        radius: Look.sq ? 0 : (on ? 22 : 12)
                        color: on ? pal.primary : (chM.containsMouse ? pal.cardHi : pal.card)
                        Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(180) } }
                        Row {
                            id: chRow
                            anchors.centerIn: parent
                            spacing: 6
                            MIcon { anchors.verticalCenter: parent.verticalCenter; size: 17; filled: ch.on; name: ch.on ? "check" : modelData.i; glyph: ""; color: ch.on ? pal.inkPrimary : pal.fg }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.n; color: ch.on ? pal.inkPrimary : pal.fg
                                font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.DemiBold }
                        }
                        scale: chM.pressed ? 0.94 : 1
                        Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
                        MouseArea { id: chM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wp.kind = modelData.k }
                    }
                }
            }
            IconBtn { icon: wp.flow ? "view_carousel" : "view_array"; onHit: wp.setView(wp.flow ? "carousel" : "coverflow") }
            IconBtn { icon: "shuffle"; onHit: wp.shuffle() }
            IconBtn { icon: "close"; onHit: wp.open = false }
        }
    }

    // ---------- under the carousel: where you are, and Set ----------
    Item {
        id: foot
        width: Math.max(wp.heroW, 420); height: 56
        anchors.horizontalCenter: parent.horizontalCenter
        y: car.y + car.height + 26 + (1 - wp.et) * 30
        opacity: wp.clamp01((wp.et - 0.3) * 1.6)
        visible: wp.shown.length > 0
        Column {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text { text: (wp.sel + 1) + " / " + wp.shown.length + (wp.dirs > 1 ? "  ·  " + wp.dirs + Tr.t(" folders") : "")
                color: Look.macMode ? pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { text: Tr.t("Enter sets it  ·  Ctrl+S: favourite  ·  Tab: All, Pictures, Favourites"); color: Look.macMode ? pal.dim : Qt.rgba(1, 1, 1, 0.6); font.family: Fonts.main; font.pixelSize: 11 }
        }
        // Set as wallpaper, or "In use" when it is the one you have (the button turns into a pill with a check)
        Rectangle {
            id: setB
            readonly property bool inUse: wp.shown[wp.sel] !== undefined && wp.shown[wp.sel].path === wp.current
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: setRow.implicitWidth + 40; height: 52
            radius: Look.sq ? 0 : (setM.pressed ? 14 : 26)
            color: inUse ? pal.container : pal.primary
            Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutBack } }
            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(220) } }
            Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }
            Row {
                id: setRow
                anchors.centerIn: parent
                spacing: 8
                MIcon { anchors.verticalCenter: parent.verticalCenter; size: 20; filled: true; name: setB.inUse ? "check_circle" : "wallpaper"; glyph: ""
                    color: setB.inUse ? pal.inkContainer : pal.inkPrimary }
                Text { anchors.verticalCenter: parent.verticalCenter; text: setB.inUse ? Tr.t("In use") : Tr.t("Set as wallpaper")
                    color: setB.inUse ? pal.inkContainer : pal.inkPrimary; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
            }
            MouseArea { id: setM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: if (wp.shown[wp.sel] && !setB.inUse) wp.apply(wp.shown[wp.sel].path) }
        }
    }

    component IconBtn: Item {
        id: ib
        property string icon: ""
        signal hit()
        width: 44; height: 44
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (ibm.pressed ? 14 : 22); color: ibm.containsMouse ? pal.cardHi : pal.card
            Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } } }
        MIcon { anchors.centerIn: parent; size: 20; filled: true; name: ib.icon; glyph: ""; color: pal.fg }
        MouseArea { id: ibm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.hit() }
    }
}
