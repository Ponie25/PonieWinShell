import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0

// The DarkShadow Launcher: the app launcher of this shell (Settings > Launcher, SUPER + R, ALT + Space), in Material 3
// Expressive (LauncherM3.qml draws it) in your theme's colors and the icon style of Edit mode > Icons. V4.91: three
// styles: Drawer (big icons, filter chips, all apps in a grid), Spotlight (a search bar and a list that grows as you
// type) and Side sheet (a tall panel at the edge of the screen). This file finds things; LauncherM3.qml shows them.
// Type to search, arrows or Tab to move, Enter to open, Esc to close. "2+2" calculates and "10 km in mi" or "100 usd pln" converts (Enter copies the result),
// files in your home show after three letters ("/" in front: only files), anything else can be searched on the web. The apps you open most come first.
// V5.03: ":" in front finds emoji (":fire", ":heart", ":kot"): Enter copies it and pastes it where you were typing.
Window {
    required property var host
    signal finished()
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    // Preserve the screen coordinates in LauncherM3. Only allocate a swapchain
    // around its visible extent. Menus can extend beyond the card on either axis.
    readonly property Item menu: quickLoader.item ?? contextLoader.item
    // The spring unfolds the card and scales it at the same time.
    readonly property int springPad: Look.popoverPad(m3.cw, m3.side ? 0 : 2 * Math.max(box.placeH, box.fullH), m3.side ? 40 : 14)
    readonly property int cropX: Math.floor(Math.max(0, Math.min(m3.side ? 0 : box.x - springPad, menu?.x ?? host.screenW)))
    readonly property int cropY: Math.floor(Math.max(0, Math.min(m3.side ? 0 : box.y0 - 14 - springPad, menu?.y ?? host.screenH)))
    x: host.screenX + cropX; y: host.screenY + cropY
    width: Math.ceil(Math.min(host.screenW, Math.max((m3.side ? 12 : box.x) + m3.cw + springPad,
                     menu ? menu.x + menu.width : 0))) - cropX
    height: Math.ceil(Math.min(host.screenH, Math.max(m3.side ? host.screenH : box.y0 + box.fullH + 14 + springPad,
                      menu ? menu.y + menu.height : 0))) - cropY
    function activatePanel() { if (open) requestActivate() }
    onVisibleChanged: {
        if (visible) Qt.callLater(activatePanel)
        else finished()
    }
    onActiveChanged: if (!active) open = false
    onClosing: open = false
    id: ln
    property bool open: false
    onOpenChanged: if (!open) {
        ctx = null; qs = false
        focusTimer.stop(); fileT.stop()
        files = []; filesFor = ""
    }

    // ---------- settings (rice-rofi state) ----------
    readonly property var rs: ConfigBackend.rofiConfig
    onRsChanged: if (open) Qt.callLater(recompute)
    // the style: drawer (the old List, Grid, Split, Bar and Classic come here too), spotlight, side
    readonly property string lay: rs.layout === "spotlight" || rs.layout === "side" ? rs.layout : "drawer"
    readonly property string where: rs.position === "top" || rs.position === "bottom" ? rs.position : "center"
    readonly property real alpha: rs.transparency === false ? 1 : (rs.opacity !== undefined ? rs.opacity : 0.82)
    readonly property bool icons: rs.icons !== false
    readonly property int nlines: Number.isFinite(rs.lines) ? Math.max(3, Math.min(14, rs.lines)) : 8
    readonly property string ff: Fonts.main
    readonly property bool mat: true
    // Preserve the context menu's local +0.12 before applying glass strength.
    readonly property real menuAlpha: Look.golden && (rs.transparency === false || Look.reduceGlass) ? 1
        : Math.min(1, alpha + 0.12) * (Look.golden ? Look.glassOpacity : 1)
    NPal {
        id: lpal
        theme: "shell"
        backgroundTone: -1  // RustyMacOS Spotlight uses Theme::night on both desktops.
        alpha: Look.golden ? (ln.rs.transparency === false ? 1 : ln.alpha * Look.glassOpacity) : Math.max(0.6, ln.alpha)
    }
    // the menus' colors (col() turns them into colors with their own see-through)
    readonly property var th: ({ bg: lpal.surface, alt: lpal.card, fg: lpal.fg, dim: lpal.dim, sel: lpal.primary, selfg: lpal.inkPrimary, bd: lpal.line })
    function col(h, a) {            // "#rrggbb" or "#rrggbbaa" (like rofi) to a color; a color stays one
        if (typeof h === "object" && h !== null) return Qt.rgba(h.r, h.g, h.b, a !== undefined ? a : h.a)
        const s = String(h).replace("#", "")
        const al = s.length >= 8 ? parseInt(s.substr(6, 2), 16) / 255 : 1
        return Qt.rgba(parseInt(s.substr(0, 2), 16) / 255, parseInt(s.substr(2, 2), 16) / 255, parseInt(s.substr(4, 2), 16) / 255, a !== undefined ? a : al)
    }

    // ---------- the apps ----------
    property string query: ""
    property var usage: ({})
    // your favorites: first in the list (and ahead in a search). Right click an app (or Ctrl + D) adds or takes it
    // away; ~/.config/rice/launcher-favs.json
    property var favs: []
    function isFav(id) { return favs.indexOf(id) >= 0 }
    function toggleFav(r) {
        if (!r || r.kind !== "app" || !r.id) return
        const l = favs.slice(), i = l.indexOf(r.id)
        if (i >= 0) l.splice(i, 1); else l.unshift(r.id)
        favs = l
        LauncherBackend.save("favorites", JSON.stringify(l))
        Sfx.play("click")
        const keep = cur; recompute(); cur = Math.min(keep, Math.max(0, results.length - 1))
    }
    Component.onCompleted: LauncherBackend.start()
    property int cur: 0
    readonly property var apps: JSON.parse(LauncherBackend.apps)
    // the app list was read again (an app was installed or removed, rice-app wrote its entries): Quickshell deletes
    // the old entries, so the results are made again at once. Kept, they pointed at deleted entries and the whole
    // shell crashed the next time the launcher showed them (V4.85)
    onAppsChanged: Qt.callLater(recompute)
    property var results: []
    function sub(s, q) {            // letters of q appear in s in order
        let i = 0
        for (let k = 0; k < s.length && i < q.length; k++) if (s[k] === q[i]) i++
        return i === q.length
    }
    function score(e, q) {
        const n = (e.name || "").toLowerCase()
        if (n === q) return 1000
        if (n.indexOf(q) === 0) return 900 - n.length * 0.1
        if (n.indexOf(" " + q) >= 0) return 800
        const at = n.indexOf(q)
        if (at >= 0) return 700 - at
        const g = ((e.genericName || "") + " " + (e.keywords ? e.keywords.join(" ") : "")).toLowerCase()
        if (g.indexOf(q) >= 0) return 400
        if ((e.comment || "").toLowerCase().indexOf(q) >= 0) return 250
        if (q.length >= 2 && sub(n, q)) return 150
        return -1
    }
    function calc(q) {
        const s = q.replace(/^=/, "").trim()
        if (s === "" || !/^[0-9+\-*\/%^().,\s]+$/.test(s) || !/[+\-*\/%^]/.test(s.replace(/^[-+]/, ""))) return null
        try {
            const v = Function('"use strict"; return (' + s.replace(/\^/g, "**").replace(/,/g, ".") + ")")()
            if (typeof v === "number" && isFinite(v)) return String(Math.round(v * 1e10) / 1e10)
        } catch (e) { }
        return null
    }
    // ---------- V5.03: emoji (":" in front) ----------
    // emoji.json: [emoji, its Unicode name, the group, more words (English and Polish)], read the first time ":" is typed
    property var emojis: []
    property bool emoWanted: false
    onEmoWantedChanged: if (emoWanted) emojis = JSON.parse(LauncherBackend.read("emoji"))
    function emojiFind(q) {
        const words = q.split(/\s+/).filter(function(w) { return w !== "" })
        const out = []
        for (let i = 0; i < emojis.length; i++) {
            const e = emojis[i]
            const hay = e[1] + " " + e[3]
            let sc = 0, ok = true
            for (const w of words) {
                const at = hay.indexOf(w)
                if (at < 0) { ok = false; break }
                sc += at === 0 ? 30 : (hay.charAt(at - 1) === " " ? 15 : 2)
            }
            if (!ok) continue
            if (e[3] !== "") sc += 12                       // the ones people use most have extra words
            out.push({ s: sc - i * 0.001, e: e })
        }
        out.sort(function(a, b) { return b.s - a.s })
        return out.slice(0, 60).map(function(x) {
            const n = x.e[1]
            return { kind: "emoji", name: n.charAt(0).toUpperCase() + n.slice(1), sub: x.e[3], val: x.e[0] }
        })
    }
    function recompute() {
        if (query.indexOf(":") === 0) {
            emoWanted = true
            const eq = query.slice(1).trim().toLowerCase()
            results = emojis.length === 0 ? [] : (eq === "" ? emojis.filter(function(e) { return e[3] !== "" }).slice(0, 60).map(function(e) {
                const n = e[1]; return { kind: "emoji", name: n.charAt(0).toUpperCase() + n.slice(1), sub: e[3], val: e[0] } }) : emojiFind(eq))
            resetScroll()
            cur = 0
            return
        }
        const q = query.trim().toLowerCase()
        const out = []
        const list = []
        for (let i = 0; i < apps.length; i++) {
            const e = apps[i]
            const u = Math.min(usage[e.id] || 0, 30)
            const fv = favs.indexOf(e.id)
            const fb = fv >= 0 ? 100000 - fv : 0
            if (lay !== "spotlight" && cat !== "" && !inCat(e, cat, fv >= 0)) continue
            if (q === "") list.push({ e: e, s: u * 10 + fb })
            else { const sc = score(e, q); if (sc >= 0) list.push({ e: e, s: sc + u * 4 + (fv >= 0 ? 150 : 0) }) }
        }
        // the drawer and the side sheet before you type: the grid goes A to Z (the most used are the big icons above it)
        const az = lay !== "spotlight" && q === ""
        if (az) { freqList = list.slice().sort(function(a, b) { return b.s - a.s }).filter(function(x) { return x.s > 0 }).slice(0, 8).map(function(x) {
                      return { kind: "app", name: x.e.name, sub: "", entry: x.e, id: x.e.id } }) }
        list.sort(function(a, b) { return !az && b.s !== a.s ? b.s - a.s : (a.e.name || "").localeCompare(b.e.name || "") })
        const c = q !== "" ? calc(query) : null
        if (c !== null) out.push({ kind: "calc", name: "= " + c, sub: Tr.t("Press Enter to copy the result"), val: c })
        // "10 km in mi", "100 usd pln": units and money (Conv.qml; the rates are fetched only when you type money)
        if (q !== "" && /^\s*-?[\d.,]/.test(query)) {
            if (Conv.looksLikeMoney(query)) Conv.ask()
            const cvr = Conv.parse(query)
            if (cvr) out.push({ kind: "calc", name: "= " + cvr.text, sub: cvr.from + "  ·  " + Tr.t("Press Enter to copy the result"), val: cvr.val })
        }
        for (let i = 0; i < list.length && i < 80; i++)
            out.push({ kind: "app", name: list[i].e.name, sub: list[i].e.genericName || list[i].e.comment || "", entry: list[i].e, id: list[i].e.id })
        // files in your home (rice-find files), after a few letters; "/" in front: only files
        const fq = query.trim().replace(/^\//, "").trim()
        if (fq === filesFor) for (let i = 0; i < files.length; i++)
            out.push({ kind: "file", name: files[i].name, sub: files[i].where, path: files[i].path, dir: files[i].dir })
        if (q !== "") out.push({ kind: "web", name: Tr.t("Search the web for") + " \"" + query.trim() + "\"", sub: "DuckDuckGo", q: query.trim() })
        if (query.trim().indexOf("/") === 0) { for (let i = out.length - 1; i >= 0; i--) if (out[i].kind !== "file") out.splice(i, 1) }
        results = out
        resetScroll()
        cur = 0
    }
    onQueryChanged: if (open) { recompute(); fileT.restart() }

    // ---------- V4.90: Material: the filter chips, the icon style, the keys ----------
    property string cat: ""
    property var freqList: []           // Material: the apps you use most and your favorites
    onCatChanged: if (open) recompute()
    readonly property var catDefs: [
        { id: "fav", name: "Favorites", c: [] },
        { id: "net", name: "Internet", c: ["Network", "WebBrowser", "Email", "Chat", "InstantMessaging"] },
        { id: "media", name: "Media", c: ["AudioVideo", "Audio", "Video", "Music", "Player"] },
        { id: "games", name: "Games", c: ["Game"] },
        { id: "dev", name: "Development", c: ["Development", "IDE", "TextEditor"] },
        { id: "gfx", name: "Graphics", c: ["Graphics", "Photography", "2DGraphics", "3DGraphics"] },
        { id: "office", name: "Office", c: ["Office", "Education"] },
        { id: "sys", name: "System", c: ["System", "Settings", "Monitor", "PackageManager"] },
        { id: "util", name: "Utilities", c: ["Utility", "Accessories", "FileManager", "TerminalEmulator", "Archiving"] }
    ]
    function inCat(e, id, fav) {
        if (id === "fav") return fav
        let d = null
        for (let i = 0; i < catDefs.length; i++) if (catDefs[i].id === id) d = catDefs[i]
        if (!d) return true
        const c = e.categories || []
        for (let i = 0; i < c.length; i++) if (d.c.indexOf(c[i]) >= 0) return true
        return false
    }
    // the chips: All, then only those that have apps (Favorites once you have some)
    readonly property var cats: {
        const out = [{ id: "", name: "All" }]
        for (let k = 0; k < catDefs.length; k++) {
            const d = catDefs[k]
            if (d.id === "fav") { if (favs.length > 0) out.push(d); continue }
            for (let i = 0; i < apps.length; i++) if (inCat(apps[i], d.id, false)) { out.push(d); break }
        }
        return out
    }
    readonly property int mcols: m3 ? m3.cols : 6
    // the grid before you type moves by rows with up and down
    readonly property bool gridNow: lay !== "spotlight" && query.trim() === ""
    function groupName(k) { return ({ calc: "Result", app: "Apps", file: "Files", web: "The web", emoji: "Emoji" })[k] || "" }
    function fileIcon(r) {
        const ext = (String(r.name).split(".").pop() || "").toLowerCase()
        const m = { png: "image-x-generic", jpg: "image-x-generic", jpeg: "image-x-generic", webp: "image-x-generic", gif: "image-x-generic",
                    mp4: "video-x-generic", mkv: "video-x-generic", webm: "video-x-generic", mp3: "audio-x-generic", flac: "audio-x-generic",
                    pdf: "application-pdf", zip: "package-x-generic", gz: "package-x-generic", tar: "package-x-generic",
                    sh: "text-x-script", py: "text-x-script", qml: "text-x-script" }
        return m[ext] || "text-x-generic"
    }
    // how app icons look: Edit mode > Icons (desktop.json "icons"); "auto" is the app's own picture here
    readonly property var iconCfg: ConfigBackend.desktopConfig.icons
    DockConfigEdits { id: dockEdits; backend: ConfigBackend; saved: ConfigBackend.desktopConfig.dock }
    readonly property var dockApps: dockEdits.config.apps || []
    function appId(r) { return r && r.entry ? r.entry.id : "" }
    function onDock(r) { return dockApps.indexOf(appId(r)) >= 0 }
    function togglePin(r) { dockEdits.setPin(appId(r), !onDock(r)) }
    readonly property string iLook: iconCfg.look && iconCfg.look !== "auto" ? iconCfg.look : "original"
    readonly property string iShape: iconCfg.shape && iconCfg.shape !== "auto" && iconCfg.shape !== "none" ? iconCfg.shape : ""
    // the keys of the search field (both looks)
    function keyNav(e, inp) {
        const ctrl = (e.modifiers & Qt.ControlModifier) !== 0
        const grid = gridNow, cols = mcols
        if (e.key === Qt.Key_Escape) { if (ctx || qs) { ctx = null; qs = false } else if (cat !== "" && query === "") cat = ""; else closePanel(); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { activate(results[cur]); e.accepted = true }
        else if (ctrl && e.key === Qt.Key_D) { toggleFav(results[cur]); e.accepted = true }
        else if (lay !== "spotlight" && ctrl && e.key === Qt.Key_Tab) { const i = cats.findIndex(function(c) { return c.id === cat }); cat = cats[(i + 1) % cats.length].id; e.accepted = true }
        else if (e.key === Qt.Key_Down || (e.key === Qt.Key_Tab && !(e.modifiers & Qt.ShiftModifier)) || (ctrl && (e.key === Qt.Key_J || e.key === Qt.Key_N))) { move(grid && e.key === Qt.Key_Down ? cols : (grid && e.key !== Qt.Key_Tab ? cols : 1)); e.accepted = true }
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab || (ctrl && (e.key === Qt.Key_K || e.key === Qt.Key_P))) { move(grid && e.key !== Qt.Key_Backtab ? -cols : -1); e.accepted = true }
        else if (grid && e.key === Qt.Key_Right && inp.cursorPosition === inp.text.length) { move(1); e.accepted = true }
        else if (grid && e.key === Qt.Key_Left && inp.cursorPosition === 0) { move(-1); e.accepted = true }
        else if (e.key === Qt.Key_PageDown) { move(grid ? cols * 3 : nlines); e.accepted = true }
        else if (e.key === Qt.Key_PageUp) { move(grid ? -cols * 3 : -nlines); e.accepted = true }
    }
    // ---------- files: asked a moment after you stop typing ----------
    property var files: []
    property string filesFor: ""
    Timer {
        id: fileT
        interval: 260
        onTriggered: {
            const fq = ln.query.trim().replace(/^\//, "").trim()
            if (fq.length < 3 && !(ln.query.trim().indexOf("/") === 0 && fq.length >= 2)) { ln.files = []; ln.filesFor = ""; return }
            if (fq === ln.filesFor) return
            if (ln.searching) { fileT.restart(); return }
            ln.searching = true
            LauncherBackend.find(fq)
        }
    }
    property bool searching: false
    Connections {
        target: LauncherBackend
        function onFilesReady(want, raw) {
            ln.searching = false
            if (!ln.open) return
            if (want !== ln.query.trim().replace(/^\//, "").trim()) { fileT.restart(); return }
            ln.files = JSON.parse(raw); ln.filesFor = want
            const keep = ln.cur; ln.recompute(); ln.cur = Math.min(keep, Math.max(0, ln.results.length - 1))
        }
    }
    Connections { target: Conv; function onRatesChanged() { if (ln.open && ln.query !== "") ln.recompute() } }
    onUsageChanged: if (open) recompute()

    // ---------- opening and closing ----------
    function openPanel() {
        LauncherBackend.rememberTarget()
        hoverAt = Qt.point(-1, -1)
        query = ""
        cat = ""
        favs = JSON.parse(LauncherBackend.read("favorites")).filter(x => typeof x === "string")
        usage = JSON.parse(LauncherBackend.read("usage"))
        open = true
        recompute()
        focusTimer.restart()
    }
    function closePanel() { open = false }
    // V6.11 (issue #34): a result is picked by pointing only when the pointer really moves. The list changes under
    // a pointer that stands still while you type, and that gave hover events too, so Enter opened whatever happened
    // to be under it. hoverAt: where the pointer was last; (-1, -1) right after opening.
    property point hoverAt: Qt.point(-1, -1)
    function pointerMoved(item, m) {
        const p = item.mapToItem(null, m.x, m.y), was = hoverAt
        hoverAt = p
        if (was.x < 0) return false
        return Math.abs(p.x - was.x) + Math.abs(p.y - was.y) >= 4
    }
    Timer { id: focusTimer; interval: 40; onTriggered: m3.input.forceActiveFocus() }
    function bump(id) {
        const n = Object.assign({}, usage); n[id] = (n[id] || 0) + 1; usage = n
        LauncherBackend.save("usage", JSON.stringify(n))
    }
    function activate(r) {
        if (!r) return
        // close first (and give the keyboard back), then start the app: the new window gets the focus and the
        // launcher never stays on top of it, even if something below fails
        closePanel()
        try { Sfx.play("select") } catch (e) { }
        try {
            if (r.kind === "app") { if (LauncherBackend.launch(r.id)) bump(r.id) }
            else if (r.kind === "calc") LauncherBackend.copy(r.val)
            else if (r.kind === "emoji") LauncherBackend.emoji(r.val)
            else if (r.kind === "web") Qt.openUrlExternally("https://duckduckgo.com/?q=" + encodeURIComponent(r.q))
            else if (r.kind === "file") LauncherBackend.openFile(r.path, false)
        } catch (e) { console.warn("launcher: could not start " + r.name + ": " + e) }
    }
    function move(d) { if (results.length > 0) cur = Math.max(0, Math.min(results.length - 1, cur + d)) }

    // ---------- V4.87: a menu on the right click (open, favorite, pin to the dock) and quick settings (the gear) ----------
    property var ctx: null              // { r, x, y }
    property bool qs: false
    function menuFor(r, p) { if (r) { qs = false; ctx = { r: r, x: p.x, y: p.y } } }
    function setv(k, v) {
        // shown at once (as a number or a yes/no, like rice-rofi state gives them back)
        const x = v === "true" ? true : v === "false" ? false : (typeof v === "string" && /^[0-9.]+$/.test(v) ? Number(v) : v)
        ConfigBackend.setLauncher(k, x)
    }

    // ---------- window ----------
    visible: open || (m3.p > 0.005 && !closeT.done)
    // if the closing animation ever stalls (the compositor sent no frames for a moment), it still goes away
    PanelCloseTimer { id: closeT; panelOpen: open; interval: 600 }
    readonly property Item box: m3.card
    color: "transparent"
    MouseArea { anchors.fill: parent; onClicked: { if (ln.ctx || ln.qs) { ln.ctx = null; ln.qs = false } else ln.closePanel() } }

    LauncherM3 { id: m3; ln: ln; pal: lpal }

    // smooth scrolling: the wheel and the keys move the view with an easing animation
    property bool noScroll: false
    function clampY(v, view) { return Math.max(0, Math.min(v, view.contentHeight - view.height)) }
    function glide(view, anim, y) {
        const to = clampY(y, view)
        anim.stop(); anim.from = view.contentY; anim.to = to; anim.start()
    }
    function wheel(view, anim, e, h) {
        // a touchpad: the list follows the fingers (a glide per event lagged behind them)
        if (e.pixelDelta.y !== 0) { anim.stop(); view.contentY = clampY(view.contentY - e.pixelDelta.y * 1.4, view); return }
        const d = e.angleDelta.y * 1.9
        const base = anim.running ? anim.to : view.contentY
        glide(view, anim, base - d)
    }
    function resetScroll() { if (m3) m3.reset() }
    onCurChanged: if (!noScroll) m3.follow()

    // ---------- the right-click menu ----------
    Loader {
        id: contextLoader
        x: -ln.cropX; y: -ln.cropY
        active: ln.ctx !== null
        sourceComponent: Rectangle {
            id: ctxM
            visible: ln.ctx !== null
            width: 232
            height: ctxC.implicitHeight + 12
            x: ln.ctx ? Math.min(ln.host.screenW - width - 8, ln.box.x + ln.ctx.x) : 0
            y: ln.ctx ? Math.min(ln.host.screenH - height - 8, ln.box.y + ln.ctx.y) : 0
            radius: Look.sq ? 0 : 22
            ShellGlass {
                id: popupGlass
                dark: !Look.golden || !lpal.light
                on: Look.liquid && ln.rs.transparency !== false
                opacity: Look.golden ? ln.menuAlpha : Look.glassOpacity
            }
            color: ln.col(ln.th.bg, ln.menuAlpha)
            border.width: Look.golden && popupGlass.painted ? 0 : 1; border.color: ln.col(ln.th.bd)
            MouseArea { anchors.fill: parent }
            Column {
                id: ctxC
                x: 6; y: 6
                width: parent.width - 12
                readonly property var r: ln.ctx ? ln.ctx.r : null
                readonly property bool app: !!(r && r.kind === "app")
                LItem { sym: "open_in_new"; glyph: "\uf35d"; text: Tr.t("Open"); onPicked: { const r = ctxC.r; ln.ctx = null; ln.activate(r) } }
                LItem { visible: ctxC.app; sym: "star"; glyph: "\uf005"; text: ctxC.app && ln.isFav(ctxC.r.id) ? Tr.t("Remove from favorites") : Tr.t("Add to favorites")
                    onPicked: { ln.toggleFav(ctxC.r); ln.ctx = null } }
                LItem { visible: ctxC.app; sym: "keep"; glyph: "\uf08d"; text: ctxC.app && ln.onDock(ctxC.r) ? Tr.t("Unpin from the dock") : Tr.t("Pin to the dock")
                    onPicked: { ln.togglePin(ctxC.r); ln.ctx = null } }
                LItem { visible: !!(ctxC.r && ctxC.r.kind === "file"); sym: "folder_open"; glyph: "\uf07c"; text: Tr.t("Open its folder")
                    onPicked: { LauncherBackend.openFile(ctxC.r.path, true); ln.ctx = null; ln.closePanel() } }
            }
        }
    }

    // ---------- quick settings (the gear) ----------
    Loader {
        id: quickLoader
        x: -ln.cropX; y: -ln.cropY
        active: ln.qs && ln.open
        sourceComponent: Rectangle {
            id: qsP
            visible: ln.qs && ln.open
            width: 300
            height: qsC.implicitHeight + 28
            readonly property bool side: ln.box.x + ln.box.width + 12 + width < ln.host.screenW - 8
            x: side ? ln.box.x + ln.box.width + 12 : Math.max(8, ln.box.x + ln.box.width - width)
            y: side ? Math.max(8, Math.min(ln.host.screenH - height - 8, ln.box.y)) : Math.min(ln.host.screenH - height - 8, ln.box.y + 84)
            radius: Look.sq ? 0 : 28
            ShellGlass {
                id: popupGlass
                dark: !Look.golden || !lpal.light
                on: Look.liquid && ln.rs.transparency !== false
                opacity: Look.golden ? ln.menuAlpha : Look.glassOpacity
            }
            color: ln.col(ln.th.bg, ln.menuAlpha)
            border.width: Look.golden && popupGlass.painted ? 0 : 1; border.color: ln.col(ln.th.bd)
            opacity: visible ? 1 : 0
            MouseArea { anchors.fill: parent }
            Column {
                id: qsC
                x: 14; y: 14
                width: parent.width - 28
                spacing: 12
                DText { text: Tr.t("Launcher"); font.family: ln.ff; font.pixelSize: 16; font.weight: Font.DemiBold; color: ln.col(ln.th.fg) }
                LSeg { title: Tr.t("Style"); value: ln.lay; opts: [["drawer", Tr.t("Drawer")], ["spotlight", Tr.t("Spotlight")], ["side", Tr.t("Side sheet")]]
                    onChosen: function(v) { ln.setv("layout", v) } }
                LSeg { visible: ln.lay !== "side"; title: Tr.t("Position"); value: ln.where; opts: [["top", Tr.t("Top")], ["center", Tr.t("Center")], ["bottom", Tr.t("Bottom")]]
                    onChosen: function(v) { ln.setv("position", v) } }
                LSeg { title: Tr.t("Icons"); value: ln.icons ? "on" : "off"; opts: [["on", Tr.t("Shown")], ["off", Tr.t("Hidden")]]
                    onChosen: function(v) { ln.setv("icons", v === "on" ? "true" : "false") } }
                LStep { title: Tr.t("Rows"); value: ln.nlines; lo: 3; hi: 14; step: 1; onPick: function(v) { ln.setv("lines", v) } }
                LStep { title: Tr.t("Width"); value: ln.rs.width || 620; lo: 360; hi: 1200; step: 40; unit: " px"; onPick: function(v) { ln.setv("width", v) } }
                LStep { title: Tr.t("See-through"); value: Math.round((1 - ln.alpha) * 100); lo: 0; hi: 70; step: 5; unit: " %"
                    onPick: function(v) { ln.setv("opacity", (1 - v / 100).toFixed(2)) } }
                LItem { sym: "settings"; glyph: "\uf013"; text: Tr.t("All launcher settings")
                    onPicked: { ln.closePanel(); ConfigBackend.openSettings("launcher") } }
            }
        }
    }

    component LItem: Rectangle {
        id: li
        property string sym: ""
        property string glyph: ""
        property string text: ""
        signal picked()
        width: parent ? parent.width : 200
        height: visible ? 40 : 0
        radius: Look.sq ? 0 : (14)
        color: lim.containsMouse ? ln.col(ln.th.alt) : "transparent"
        MIcon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: li.sym; glyph: li.glyph; size: 17; color: ln.col(ln.th.dim) }
        DText { x: 42; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 50; elide: Text.ElideRight
            text: li.text; font.family: ln.ff; font.pixelSize: 13; color: ln.col(ln.th.fg) }
        MouseArea { id: lim; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: li.picked() }
    }
    component LSeg: Column {
        id: ls
        property string title: ""
        property string value: ""
        property var opts: []
        signal chosen(string v)
        width: parent ? parent.width : 260
        spacing: 6
        DText { text: ls.title; font.family: ln.ff; font.pixelSize: 12; color: ln.col(ln.th.dim) }
        Rectangle {
            width: parent.width; height: 36; radius: Look.sq ? 0 : (18)
            color: ln.col(ln.th.alt)
            Row {
                anchors.fill: parent; anchors.margins: 3
                Repeater {
                    model: ls.opts
                    Rectangle {
                        id: so
                        required property var modelData
                        readonly property bool on: modelData[0] === ls.value
                        width: (ls.width - 6) / ls.opts.length; height: 30; radius: Look.sq ? 0 : (15)
                        color: on ? ln.col(ln.th.sel) : (som.containsMouse ? ln.col(ln.th.bg, 0.5) : "transparent")
                        Behavior on color { ColorAnimation { duration: Look.golden ? Look.motionDuration(140) : 140 } }
                        DText { anchors.centerIn: parent; text: so.modelData[1]; font.family: ln.ff; font.pixelSize: 12
                            font.weight: so.on ? Font.DemiBold : Font.Normal; color: so.on ? ln.col(ln.th.selfg) : ln.col(ln.th.fg) }
                        MouseArea { id: som; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ls.chosen(so.modelData[0]) }
                    }
                }
            }
        }
    }
    component LStep: Item {
        id: lst
        property string title: ""
        property int value: 0
        property int lo: 0
        property int hi: 10
        property int step: 1
        property string unit: ""
        signal pick(int v)
        width: parent ? parent.width : 260
        height: 36
        DText { anchors.verticalCenter: parent.verticalCenter; text: lst.title; font.family: ln.ff; font.pixelSize: 13; color: ln.col(ln.th.fg) }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Repeater {
                model: [-1, 0, 1]
                Item {
                    id: sb
                    required property int modelData
                    width: modelData === 0 ? 64 : 32; height: 32
                    Rectangle {
                        visible: sb.modelData !== 0
                        anchors.fill: parent; radius: Look.sq ? 0 : (16)
                        color: sbm.containsMouse ? ln.col(ln.th.sel) : ln.col(ln.th.alt)
                        opacity: (sb.modelData < 0 ? lst.value > lst.lo : lst.value < lst.hi) ? 1 : 0.35
                        MIcon { anchors.centerIn: parent; name: sb.modelData < 0 ? "remove" : "add"; glyph: sb.modelData < 0 ? "\uf068" : "\uf067"; size: 15
                            color: sbm.containsMouse ? ln.col(ln.th.selfg) : ln.col(ln.th.fg) }
                        MouseArea { id: sbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: lst.pick(Math.max(lst.lo, Math.min(lst.hi, lst.value + sb.modelData * lst.step))) }
                    }
                    DText { visible: sb.modelData === 0; anchors.centerIn: parent; text: lst.value + lst.unit; font.family: ln.ff; font.pixelSize: 13; color: ln.col(ln.th.fg) }
                }
            }
        }
    }

}
