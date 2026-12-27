import QtQuick
import LiquidGlass

Window {
    id: win
    title: "Rice Settings"
    flags: Qt.Window | Qt.FramelessWindowHint
    visible: true
    color: "transparent"
    readonly property var scr0: screen
    readonly property int sw0: scr0 ? scr0.width : 1920
    readonly property int sh0: scr0 ? scr0.height : 1080
    width: Prefs.winW(sw0, Prefs.size)
    height: Prefs.winH(sh0, Prefs.size)

    readonly property string userName: SettingsBackend.username
    readonly property string osName: ShellConfig.osName
    function osGlyph() { return "\uf17a" }
    ProfileSection { id: hypr; name: "hypr" }
    readonly property var ha: hypr.data.anim
    ProfileSection { id: mode; name: "color_mode" }
    readonly property string colorMode: M3.golden ? ShellConfig.colorMode : mode.data
    function setColorMode(value) {
        if (M3.golden && mode.set("", value)) status = I18n.t("Applied")
    }
    readonly property bool flat: (ShellConfig.effectsConfig.lite && !ShellConfig.effectsConfig.keep_blur) || M3.minSolid
    readonly property bool noBlur: true
    readonly property bool liveReady: sheet.liveActive
    readonly property bool stars: ShellConfig.settingsAppConfig.stars ?? !M3.golden
    function sendTest() {
        if (ShellConfig.ccConfig.engine !== "shell") {
            win.status = I18n.t("Enable PonieShell notifications to send a test.")
            return
        }
        if (ShellConfig.ccConfig.dnd || (ShellConfig.gaming && ShellConfig.effectsConfig.dnd)) {
            win.status = I18n.t("Turn off Do Not Disturb to send a test.")
            return
        }
        win.status = ""
        ShellConfig.testNotificationRequested(I18n.t("Hello from PonieShell"),
            I18n.t("This is how your notifications look. Change them in Settings > Notifications."))
    }

    function setStars(on) { Prefs.save("stars", on) }
    function setAnim(k, v) { SettingsBackend.save("hypr", k, JSON.stringify(v)) }
    function setAnimStyle(v) { setAnim("style", v) }
    function closeNow() { close() }
    property string status: ""
    Connections {
        target: SettingsBackend
        function onFailed(message) { win.status = message }
    }
    readonly property var aliases: ({cursor: "cursors", niri: "komorebi", window_rules: "rules", record: "recorder", barlayout: "bar_layout", styles: "bar_styles", rofi: "launcher", notifs: "notifications", sound: "sounds", language: "languages", appearance: "themes", theme: "themes", liquid_glass: "themes", shortcuts: "keybinds", update_center: "update"})
    readonly property var supported: Object.assign(typeof SettingsBackend.applyCursor === "function" ? {cursors:9} : {}, typeof SettingsBackend.saveTool === "function" ? {komorebi:4, rules:36, gaming:16, recorder:5} : {}, typeof SettingsBackend.sampleCare === "function" ? {"care": 41, "update": 35} : {}, {"home": 0, "wallpaper": 18, "about": 17, "profiles": 43, "widgets": 12, "vibe": 42, "dock": 14, "sounds": 1, "bar": 2, "bar_layout": 3, "island": 6, "launcher": 7, "notifications": 10, "fonts": 19, "motion": 20, "themes": 34, "colors": 21, "components": 22, "shapes": 24, "region": 26, "look_feel": 29, "bar_styles": 45, "windows": 25, "languages": 31, "keybinds": 30})
    function pageIndex(key) {
        const k = key.replace(/-/g, "_")
        const n = supported[aliases[k] ?? k] ?? Number(k)
        return Object.values(supported).includes(n) ? n : 0
    }
    function navigate(key) { page = pageIndex(key) }
    property bool searchWanted: false
    property string lastQuery: ""
    function pageLoaded(slot) {
        if (!slot.seen && !slot.on && searchWanted) {
            const rows = readPage(slot)
            for (const row of rows) row.item = null
            slot.searchRows = rows
        }
        searchIndex = []
        if (searchWanted) pageAgain.restart()
    }
    Timer { id: pageAgain; interval: 120; onTriggered: win.runSearch(win.lastQuery) }

    // ---------- search: every setting on every page, found by its name, its section, its page or its text ----------
    property var results: []
    property int searchSel: 0
    property var searchIndex: []
    function invalidateSearch() {
        searchIndex = []
        for (const slot of pagesHolder.children)
            if (slot.idx !== undefined) slot.searchRows = null
        if (searchWanted) pageAgain.restart()
    }
    Connections { target: I18n; function onLangChanged() { Qt.callLater(win.invalidateSearch) } }
    Connections { target: SettingsBackend; function onChanged(section) { Qt.callLater(win.invalidateSearch) } }
    readonly property var synonyms: ({
        canvas: ["infinite"], zoom: ["infinite", "zoom"], endless: ["infinite"], infinity: ["infinite"],
        bar: ["waybar", "bar"], colour: ["color"], colors: ["color", "theme", "scheme"],
        transparent: ["opacity", "transparency"], transparency: ["opacity", "transparency"], seethrough: ["opacity"],
        round: ["rounding", "radius", "round"], corners: ["rounding", "corner"], lock: ["lock", "idle"],
        sound: ["sound", "sfx", "volume"], sounds: ["sound", "sfx"], sfx: ["sound", "sfx"], music: ["music", "welcome"],
        volume: ["volume", "sound"], mouse: ["cursor", "pointer"], pointer: ["cursor", "pointer"], font: ["font", "text"],
        fonts: ["font"], gap: ["gaps", "gap"], anim: ["animation"], animations: ["animation"], notification: ["notification", "popup"],
        popup: ["popup", "notification"], popups: ["popup", "notification"], keyboard: ["keybind", "bind", "key", "layout", "keyboard"],
        shortcut: ["keybind", "bind", "shortcut"], shortcuts: ["keybind", "bind"], screen: ["screen", "monitor", "display"],
        keybind: ["keybinds", "keys"], keybinds: ["keybinds", "keys"], hotkey: ["keybinds", "keys"], hotkeys: ["keybinds", "keys"],
        terminal: ["terminal", "shell"], kitty: ["terminal"], foot: ["terminal"], alacritty: ["terminal"], ghostty: ["terminal"],
        neofetch: ["fastfetch"], fetch: ["fastfetch"], zsh: ["shell"], bash: ["shell"], fish: ["shell"], prompt: ["shell"],
        monitor: ["monitor", "screen", "display"], dark: ["dark", "black", "theme"], wallpaper: ["wallpaper", "background"],
        background: ["background", "wallpaper"], top: ["top", "position"], bottom: ["bottom", "position"],
        place: ["position"], where: ["position"], size: ["size", "width", "height", "scale"], big: ["size", "scale"],
        speed: ["speed", "animation"], fast: ["speed"], slow: ["speed", "light", "performance"], lag: ["light", "performance"], laggy: ["light", "performance"], performance: ["light", "performance"], power: ["power", "battery"], wifi: ["wi-fi", "wifi", "network"],
        launcher: ["launcher", "apps"], rofi: ["launcher"], record: ["record", "recorder", "recording"], recording: ["record", "recorder"], video: ["record", "recorder", "video"], desktop: ["widgets", "widget"], widget: ["widgets", "widget"], hide: ["auto-hide", "hide"], apps: ["apps", "rofi", "dock"], game: ["gaming"], games: ["gaming"], layout: ["layout", "keyboard"], color: ["color", "role", "theme"], switch: ["switch", "icons"], slider: ["slider", "thickness"], wavy: ["wavy", "progress"], spring: ["spring", "motion"],
        minimal: ["minimal"], minimalist: ["minimal"], square: ["minimal", "square"], frame: ["minimal", "frame"], border: ["minimal", "frame", "border"], borders: ["minimal", "frame", "border"], dwm: ["minimal"], lilith: ["minimal"], flat: ["minimal", "flat"]
    })
    function readPage(sl) {
        const pg = win.pages[sl.idx]
        const out = []
        const ctx = { section: "" }
        const walk = function(it) {
            const kids = it.children || []
            for (let k = 0; k < kids.length; k++) {
                const c = kids[k]
                if (c.sub !== undefined && c.text !== undefined && c.topPadding !== undefined && typeof c.text === "string") {
                    ctx.section = c.text
                    if (c.text.length) out.push({ page: sl.idx, label: c.text, section: "", desc: c.sub || "", pageName: I18n.t(pg.name), item: c, kind: "section" })
                    continue
                }
                if (c.reserved !== undefined && c.label !== undefined && typeof c.label === "string" && c.label.length) {
                    out.push({ page: sl.idx, label: c.label, section: ctx.section, desc: c.desc || "", pageName: I18n.t(pg.name), item: c, kind: "row" })
                    continue
                }
                // a heading made with a plain title text: it names the section too
                if (c.kind === "title" && typeof c.text === "string" && c.text.length > 1 && c.text.length < 40 && c.font && c.font.pixelSize >= 15) {
                    ctx.section = c.text
                    continue
                }
                // a setting with its own layout (like the clock fonts): its 14 px name counts too
                if (c.kind === "body" && typeof c.text === "string" && c.font && c.font.pixelSize === 14 && !c.font.bold
                        && c.text.length > 2 && c.text.length < 40 && c.text.indexOf("<") < 0) {
                    out.push({ page: sl.idx, label: c.text, section: ctx.section, desc: "", pageName: I18n.t(pg.name), item: c.parent || c, kind: "row" })
                }
                walk(c)
            }
        }
        walk(sl)
        return out
    }
    function buildIndex() {
        const out = []
        for (const sl of pagesHolder.children) {
            if (sl.idx === undefined) continue
            const pg = win.pages[sl.idx]
            if (!pg) continue
            out.push({ page: sl.idx, label: I18n.t(pg.name), section: "", desc: I18n.t("Page"), pageName: I18n.t(pg.name), item: null, kind: "page" })
            const rows = sl.seen || sl.on ? readPage(sl) : sl.searchRows
            if (rows) for (const row of rows) out.push(row)
        }
        // the same setting twice (a page that keeps two copies of a part): once is enough
        const seen = {}
        searchIndex = out.filter(e => { const k = e.page + "|" + e.label + "|" + e.section; if (seen[k]) return false; seen[k] = true; return true })
    }
    function runSearch(q) {
        lastQuery = q
        searchWanted = q.trim() !== ""
        q = q.trim().toLowerCase()
        searchSel = 0
        if (!q.length) { pageAgain.stop(); results = []; searchIndex = []; return }
        if (!searchIndex.length) buildIndex()
        const toks = q.split(/\s+/).filter(t => t.length)
        const scored = []
        for (const e of searchIndex) {
            const L = e.label.toLowerCase(), S = e.section.toLowerCase(), P = e.pageName.toLowerCase(), D = e.desc.toLowerCase()
            let score = 0, ok = true
            for (const t of toks) {
                const alts = [t].concat(win.synonyms[t] || [])
                let best = 0
                for (const a of alts) {
                    const w = a === t ? 1 : 0.8
                    if (L.startsWith(a) || L.indexOf(" " + a) >= 0) best = Math.max(best, 7 * w)
                    else if (L.indexOf(a) >= 0) best = Math.max(best, 5 * w)
                    if (S.indexOf(a) >= 0) best = Math.max(best, 3 * w)
                    if (P.indexOf(a) >= 0) best = Math.max(best, 3 * w)
                    if (D.indexOf(a) >= 0) best = Math.max(best, 1.5 * w)
                }
                if (best === 0) { ok = false; break }
                score += best
            }
            if (!ok) continue
            if (e.kind === "page") score += 1
            if (L === q) score += 6
            scored.push({ e: e, s: score })
        }
        scored.sort((a, b) => (b.s - a.s) || (a.e.label.length - b.e.label.length))
        results = scored.slice(0, 40).map(x => x.e)
    }
    function openResult(r) {
        if (!r) return
        Sfx.play("select")
        searchIn.text = ""
        card.forceActiveFocus()
        page = r.page
        if (r.kind !== "page") { jumpTo.target = r; jumpTo.restart() }
    }
    // after the page has changed: scroll to the setting and light it up for a moment
    Timer {
        id: jumpTo
        property var target: null
        interval: 380
        onTriggered: {
            const row = target
            target = null
            if (!row || win.page !== row.page) return
            let it = row.item
            if (!it) {
                for (const sl of pagesHolder.children) {
                    if (sl.idx !== row.page) continue
                    const match = win.readPage(sl).find(e => e.label === row.label && e.section === row.section)
                    if (match) it = match.item
                    break
                }
            }
            if (!it) return
            let f = it.parent
            while (f && f.contentY === undefined) f = f.parent
            if (f) {
                const y = it.mapToItem(f.contentItem, 0, 0).y
                f.contentY = Math.max(0, Math.min(f.contentHeight - f.height, y - 30))
            }
            Qt.createQmlObject('import QtQuick; Rectangle { anchors.fill: parent; anchors.margins: -3; radius: M3.sq ? 0 : ((parent.radius !== undefined ? parent.radius : 8) + 3); color: "transparent"; border.width: 2; border.color: "#F6F5F4"; opacity: 0; z: 50;' +
                ' SequentialAnimation on opacity { running: true; NumberAnimation { to: 1; duration: 220 } PauseAnimation { duration: 500 } NumberAnimation { to: 0.35; duration: 260 } NumberAnimation { to: 1; duration: 260 } PauseAnimation { duration: 500 } NumberAnimation { to: 0; duration: 600 } ScriptAction { script: destroy() } } }', it, "searchFlash")
        }
    }
    property int page: typeof initialSettingsPage === "string" ? pageIndex(initialSettingsPage) : 0
    // Keep the original icon rail when there is not enough room
    // for labels alongside the complete settings page.
    readonly property bool labeledRail: M3.mac && width >= 1180
    readonly property int railW: labeledRail ? 220 : 80
    readonly property var pages: [
        { name: "Home", icon: "\uf015" },
        { name: "Sfx & sounds", icon: "\uf028" },
        { name: "DarkShadow bar", icon: "\uf0c9" },
        { name: "Bar layout", icon: "\uf0db" },
        { name: "Komorebi", icon: "\uf108" },
        { name: "Recorder", icon: "\uf03d" },
        { name: "Dynamic island", icon: "\uf017" },
        { name: "Launcher", icon: "\uf002" },
        { name: "Color theme", icon: "\udb80\udfd8" },
        { name: "Cursors", icon: "\uf245" },
        { name: "Notifications", icon: "\uf0f3" },
        { name: "Idle & Lockscreen", icon: "\uf023" },
        { name: "Widgets", icon: "\uf26c" },
        { name: "(removed)", icon: "" },   // index 13 stays so the page numbers after it do not move
        { name: "Dock", icon: "\uf2d0" },
        { name: "Services", icon: "" },
        { name: "Gaming hub", icon: "\uf11b" },
        { name: "About", icon: "\uf05a" },
        { name: "Wallpaper", icon: "\uf03e" },
        { name: "Fonts", icon: "\uf031" },
        { name: "Motion", icon: "\uf1e6" },
        { name: "Colors", icon: "\uf53f" },
        { name: "Components", icon: "\uf1de" },
        { name: "Keyboard", icon: "\uf11c" },
        { name: "Shapes", icon: "\uf5fd" },
        { name: "Windows", icon: "\uf2d0" },
        { name: "Language & region", icon: "\uf1ab" },
        { name: "System", icon: "\uf108" },
        { name: "Monitors", icon: "\uf108" },
        { name: "Look & Feel", icon: "\uf120" },
        { name: "Keybinds", icon: "\uf11c" },
        { name: "Languages", icon: "\uf1ab" },
        { name: "Security", icon: "\uf132" },
        { name: "Infinite Desktop", icon: "\uf065" },
        { name: "Themes", icon: "\uf53f" },
        { name: "Update Center", icon: "\uf021" },
        { name: "Window rules", icon: "\uf2d2" },
        { name: "", icon: "" },          // 37: the toolbox, gone in V4.92 (the number stays: the pages after it keep theirs)
        { name: "Account", icon: "\uf007" },
        { name: "Presets", icon: "\uf0d0" },       // 39 (V5.04)
        { name: "Explore", icon: "\uf14e" },       // 40 (V5.07)
        { name: "Care", icon: "\uf0f1" },          // 41 (V6.00)
        { name: "Vibe", icon: "\uf001" },          // 42 (V6.10)
        { name: "Profiles", icon: "\uf0c0" },      // 43 (V6.55)
        { name: "Screen time", icon: "\uf017" },   // 44 (V6.55)
        { name: "Bar styles", icon: "\uf1fc" },    // 45 (V6.60)
        { name: "Equalizer", icon: "\uf1de" }      // 46 (V6.60)
    ]


    // the sidebar: Home, then groups with an arrow (touch one to see its pages)
    readonly property var navTree: [
        { page: 0 },
        { sep: true },
        { group: "wall", name: "Wallpaper", icon: "\uf03e", sym: "wallpaper", pages: [18], caption: I18n.t("Wallpaper and the colors it gives") },
        { group: "look", name: "Appearance", icon: "\udb80\udfd8", sym: "palette", pages: [39, 40, 34, 42, 8, 21, 19, 24, 22, 9, 14], caption: I18n.t("Colors, fonts, shapes and components") },
        { group: "motion", name: "Motion", icon: "\uf1e6", sym: "animation", pages: [20], caption: I18n.t("How windows and Settings move") },
        { group: "desk", name: "Desktop", icon: "\uf108", sym: "desktop_windows", pages: [29, 33, 12, 25, 36, 4, 11], caption: I18n.t("Look & feel, widgets and windows") },
        { group: "bar", name: "Bar & launcher", icon: "\uf0c9", sym: "toolbar", pages: [2, 45, 3, 6, 7], caption: I18n.t("The bar, its styles, the dynamic island and the launcher") },
        { group: "snd", name: "Sound & language", icon: "\uf028", sym: "graphic_eq", pages: [1, 46, 10, 26], caption: I18n.t("Sounds, notifications, language and region") },
        { group: "sys", name: "System", icon: "\uf013", sym: "settings", pages: [41, 43, 44, 38, 30, 31, 28, 5, 23, 15], caption: I18n.t("Profiles, keybinds and languages") },
        { group: "game", name: "Gaming", icon: "\uf11b", sym: "sports_esports", pages: [16], caption: I18n.t("Play without distractions") },
        { group: "about", name: "About", icon: "\uf05a", sym: "info", pages: [17], caption: I18n.t("Version, system and credits") },
        { group: "upd", name: "Update Center", icon: "\uf021", sym: "system_update_alt", pages: [35], caption: I18n.t("Get the newest version, right here") }
    ].map(function(row) {
        if (!row.group) return row
        return Object.assign({}, row, {pages: row.pages.filter(i => Object.values(supported).includes(i))})
    }).filter(row => !row.group || row.pages.length > 0)
    // the navigation rail: Home, then one stop per group (Gaming hub and About are groups with one page)
    readonly property var rail: [{ gid: "", name: "Home", icon: "\uf015", sym: "home", pages: [0], caption: I18n.t("Your desktop at a glance") }]
        .concat(navTree.filter(function(n) { return n.group }).map(function(n) { return { gid: n.group, name: n.name, icon: n.icon, sym: n.sym, pages: n.pages, caption: n.caption } }))
    function railOf(idx) { for (let i = 0; i < rail.length; i++) if (rail[i].pages.indexOf(idx) >= 0) return i; return 0 }
    readonly property int curRailIdx: railOf(page)
    readonly property var curRail: rail[curRailIdx]
    property var lastIn: ({})
    function goRail(i) { const r = rail[i]; page = lastIn[i] !== undefined ? lastIn[i] : r.pages[0] }
    readonly property var navRows: {
        const out = []
        for (let i = 0; i < navTree.length; i++) {
            const n = navTree[i]
            if (n.sep) { out.push({ kind: "sep" }); continue }
            if (n.group) {
                out.push({ kind: "group", gid: n.group, name: n.name, icon: n.icon })
                for (let k = 0; k < n.pages.length; k++) out.push({ kind: "page", idx: n.pages[k], gid: n.group, child: true })
                continue
            }
            out.push({ kind: "page", idx: n.page, gid: "", child: false })
        }
        return out
    }
    readonly property var navGroups: navTree.filter(function(n) { return n.group }).map(function(n) { return n.group })
    property var navOpen: ({})
    function groupOf(idx) {
        for (let i = 0; i < navRows.length; i++) if (navRows[i].kind === "page" && navRows[i].idx === idx) return navRows[i].gid
        return ""
    }
    function toggleGroup(g) { const o = Object.assign({}, navOpen); o[g] = !(o[g] === true); navOpen = o }
    function openFor(idx) { const g = groupOf(idx); if (g !== "" && navOpen[g] !== true) { const o = Object.assign({}, navOpen); o[g] = true; navOpen = o } }
    // the row of a page; when its group is closed: the row of the group
    function navRowOf(idx) {
        let g = -1
        for (let i = 0; i < navRows.length; i++) {
            const r = navRows[i]
            if (r.kind === "page" && r.idx === idx) { if (navLayout.vis[i]) return i; g = r.gid; break }
        }
        if (g === -1) return -1
        for (let i = 0; i < navRows.length; i++) if (navRows[i].kind === "group" && navRows[i].gid === g) return i
        return -1
    }
    readonly property var navLayout: {
        const ys = [], hs = [], vis = [], gbg = {}
        let y = 0
        for (let i = 0; i < navRows.length; i++) {
            const r = navRows[i]
            if (r.kind === "sep") { ys.push(y + 4); hs.push(10); vis.push(true); y += 18; continue }
            if (r.kind === "page" && r.child) {
                if (navOpen[r.gid] !== true) { ys.push(y); hs.push(38); vis.push(false); continue }
                if (!gbg[r.gid]) gbg[r.gid] = { y: y, h: 0 }
                ys.push(y); hs.push(38); vis.push(true)
                gbg[r.gid].h += 40
                y += 40
                continue
            }
            ys.push(y); hs.push(44); vis.push(true)
            y += 48
            // a little air under an open group
            if (r.kind === "group" && navOpen[r.gid] === true) y += 3
        }
        return { ys: ys, hs: hs, vis: vis, gbg: gbg, total: y }
    }
    // where the next page comes from (Material 3 shared axis): tabs of one group slide sideways,
    // another group comes up or down like the rail
    property int prevPage: 0
    property int navX: 0
    property int navY: 0
    function navFrom(a, b) {
        const ra = railOf(a), rb = railOf(b)
        if (ra === rb) {
            const l = rail[ra].pages
            navX = l.indexOf(b) >= l.indexOf(a) ? 1 : -1; navY = 0
        } else { navX = 0; navY = rb >= ra ? 1 : -1 }
    }
    // the back arrow in the header: the pages you came through
    property var hist: []
    property int railTip: -1
    property real railTipY: 0
    property bool goingBack: false
    function goBack() {
        if (hist.length === 0) { page = 0; return }
        const h = hist.slice(); const p = h.pop(); hist = h
        goingBack = true; page = p; goingBack = false
    }
    onPageChanged: { if (!goingBack && prevPage !== page) { const h = hist.concat([prevPage]); hist = h.slice(-30) } navFrom(prevPage, page); prevPage = page; openFor(page); const n = Object.assign({}, lastIn); n[railOf(page)] = page; lastIn = n }
    Component.onCompleted: openFor(page)
    function startTour() { page = 0; tour.start() }
    function railRect(idx) {
        const item = railItems.itemAt(railOf(idx))
        if (!item) return rectOf(navFlick, 0)
        const y = item.mapToItem(card, 0, 0).y
        return { x: navFlick.x + 2, y: y, w: navFlick.width - 4, h: item.height }
    }
    function rectOf(item, pad) {
        const p = item.mapToItem(card, 0, 0), d = pad || 0
        return { x: p.x - d, y: p.y - d, w: item.width + 2 * d, h: item.height + 2 * d }
    }
    Rectangle {
        id: card
        anchors.fill: parent
        // solid while blur and transparency are off (Settings > Services, or gaming mode); the stars stay
        // see-through enough that the blur behind it shows (Hyprland: its window blur; niri: a window rule)
        color: sheet.painted ? "transparent" : win.flat ? M3.surface : M3.alpha(M3.surface, win.noBlur ? 0.96 : 0.8)
        Behavior on color { enabled: !M3.liquid; ColorAnimation { duration: 300 } }
        focus: true
        DragHandler {
            target: null
            onActiveChanged: if (active && centroid.pressPosition.y < tabs.y) win.startSystemMove()
        }
        Keys.onEscapePressed: win.closeNow()
        // opening: fades in and settles from a touch smaller (Material 3 emphasized-decelerate)
        NumberAnimation on opacity { from: 0; to: 1; duration: Prefs.animate ? 320 : 0; easing.type: Easing.BezierSpline; easing.bezierCurve: M3.liquid ? M3.smooth : [0.05, 0.7, 0.1, 1, 1, 1] }
        NumberAnimation on scale { from: 0.965; to: 1; duration: !Prefs.animate ? 0 : M3.liquid ? M3.d(500) : 560; easing.type: Easing.BezierSpline; easing.bezierCurve: M3.liquid ? M3.smooth : [0.05, 0.7, 0.1, 1, 1, 1] }

        radius: M3.liquid ? M3.rXL : 0
        PanelGlass {
            id: sheet
            // The static Qt tint and rim can be reused while decorations move.
            // DWM still composites the live desktop underneath this layer.
            layer.enabled: M3.mac && !sheet.liveActive && sheet.painted && Prefs.animate && (win.stars || Prefs.accentShape !== "circle")
            layer.smooth: true
            dark: !M3.lightGlass
            liveGlass: M3.liveGlass
            liveSolid: M3.liveSolid
            nativeBlur: true
            opacity: M3.glassOpacity
            clearTint: M3.golden ? M3.glassTint : -1
            materialRole: "sheet"
            on: M3.liquid
            wallpaper: M3.glassWall
            reduce: M3.reduceGlass
        }
        // falling stars over the whole window, behind everything (they stay put while the pages change)
        StarField {
            anchors.fill: parent
            count: 20
            readonly property bool on: win.stars && (!M3.liquid || M3.mac)
            running: Prefs.animate && win.visible && on && (!M3.mac || win.active)
            opacity: on ? (win.page === 0 ? 1 : 0.55) * (M3.mac ? 0.25 : 1) : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 400 } }
        }

        // ================= navigation rail =================
        // one stop per group; the pages of a group are tabs under the title
        Rectangle {
            id: railBg
            x: 0; y: 0
            width: win.railW
            height: parent.height
            color: "transparent"
        }

        // the pages sit on a rounded pane beside the rail (Material 3 on a big screen: the rail on the
        // window, the content on a lighter container with large corners)
        Rectangle {
            id: pane
            x: win.railW
            y: 88
            width: parent.width - x - 14
            height: parent.height - y - 14
            radius: M3.sq ? 0 : (Math.round(30 * M3.shapeK))
            color: M3.mac ? M3.alpha(M3.surfaceLow, M3.reduceGlass ? 1 : M3.glassOpacity)
                : M3.liquid ? M3.alpha(M3.surfaceLow, 0.55) : win.flat ? M3.surfaceLow : M3.alpha(M3.surfaceLow, win.noBlur ? 0.97 : 0.82)
            border.width: M3.mac ? 0 : 1
            border.color: M3.liquid ? M3.alpha(M3.ink, 0.12) : M3.alpha(M3.outlineVariant, 0.55)
        }

        // you: your picture (click: Home, right click: change it)
        Item {
            id: profile
            x: win.labeledRail ? 16 : (win.railW - width) / 2
            y: 18
            width: 52
            height: 52
            // your shape (Appearance > Shapes), turning slowly behind your letter
            Blob {
                anchors.fill: parent
                kind: Prefs.accentShape
                color: M3.primaryContainer
                RotationAnimation on rotation { from: 0; to: 360; duration: 40000; loops: Animation.Infinite
                    running: Prefs.animate && win.visible && (!M3.mac || (win.active && Prefs.accentShape !== "circle")) }
            }
            T { anchors.centerIn: parent; text: win.userName.length ? win.userName[0].toUpperCase() : "?"; font.pixelSize: 20; font.bold: true; color: M3.inkPrimaryC }
        }

        T {
            visible: win.labeledRail
            x: profile.x + profile.width + 12
            width: Math.max(0, win.railW - x - 12)
            anchors.verticalCenter: profile.verticalCenter
            text: win.userName
            font.pixelSize: 16; font.weight: Font.DemiBold; elide: Text.ElideRight
        }

        Flickable {
            id: navFlick
            x: 0
            y: 90
            width: win.railW
            height: parent.height - 90 - 12
            contentWidth: width
            contentHeight: railCol.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: railCol
                width: win.railW
                spacing: 2
                Repeater {
                    id: railItems
                    model: win.rail
                    delegate: Item {
                        id: ri
                        readonly property bool on: win.curRailIdx === index
                        // a thin line after Home and before About (the rail in groups)
                        readonly property bool gapAfter: index === 0 || (index + 1 < win.rail.length && win.rail[index + 1].gid === "about")
                        width: win.railW
                        height: 52 + (gapAfter ? 13 : 0)
                        Rectangle { visible: ri.gapAfter; anchors.horizontalCenter: parent.horizontalCenter; y: 57; width: 28; height: 1; color: M3.outlineVariant }
                        // the indicator: a pill that grows out of the middle; the open one a softer square
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 4
                            width: win.labeledRail ? win.railW - 24 : ri.on ? 52 : (rim.containsMouse ? 48 : 24)
                            height: ri.on ? 44 : 40
                            radius: M3.sq ? 0 : win.labeledRail ? M3.rS : (ri.on ? 16 * M3.shapeK : 20)
                            Behavior on radius { NumberAnimation { duration: M3.d(360); easing.type: M3.springy; easing.overshoot: 1.4 * Prefs.bounce } }
                            Behavior on height { NumberAnimation { duration: M3.d(300); easing.type: Easing.OutCubic } }
                            color: M3.mac ? (ri.on ? M3.selection : M3.insetHover) : ri.on ? M3.secondaryContainer : M3.surfaceHigh
                            opacity: ri.on || rim.containsMouse ? 1 : 0
                            Behavior on width { NumberAnimation { duration: M3.d(M3.bouncy ? 420 : 320); easing.type: M3.bouncy ? Easing.OutBack : Easing.OutCubic; easing.overshoot: 1.5 * Prefs.bounce } }
                            Behavior on opacity { NumberAnimation { duration: 160 } }
                            Behavior on color { ColorAnimation { duration: 200 } }
                        }
                        Icon {
                            // Use a single positioning binding when toggling the rail at runtime.
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.horizontalCenterOffset: win.labeledRail ? 24 + (width - parent.width) / 2 : 0
                            y: 4; height: ri.on ? 44 : 40
                            name: modelData.sym
                            glyph: modelData.icon
                            size: 21
                            filled: ri.on
                            color: ri.on ? (M3.mac ? M3.selectionInk : M3.inkSecondaryC) : M3.inkDim
                            Behavior on color { ColorAnimation { duration: 200 } }
                        }
                        T {
                            id: railLabel
                            visible: win.labeledRail
                            x: 56; y: 4; height: ri.on ? 44 : 40
                            width: Math.max(0, parent.width - x - 24)
                            text: I18n.t(modelData.name); elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 14; font.weight: ri.on ? Font.DemiBold : Font.Medium
                            color: ri.on ? M3.selectionInk : M3.ink
                        }
                        MouseArea { id: rim; width: parent.width; height: 52; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.goRail(index)
                            onContainsMouseChanged: if (containsMouse && (!win.labeledRail || railLabel.truncated)) { win.railTip = index; win.railTipY = ri.mapToItem(card, 0, 4).y } else if (win.railTip === index) win.railTip = -1 }
                    }
                }
            }
        }

        // the name of a rail item, beside it while the pointer is on it
        Rectangle {
            readonly property var it: win.railTip >= 0 && win.railTip < win.rail.length ? win.rail[win.railTip] : null
            visible: it !== null
            x: win.railW - 4
            y: win.railTipY + 4
            z: 50
            height: 36
            width: tipT.implicitWidth + 28
            radius: M3.sq ? 0 : (18)
            color: M3.inverseSurface
            T { id: tipT; anchors.centerIn: parent; text: parent.it ? I18n.t(parent.it.name) : ""; font.pixelSize: 13; font.weight: Font.Medium
                color: "#1b1c1d" }
        }

        // ================= header: where you are, search, close =================
        Rectangle {
            id: backBtn
            x: win.railW + 14
            y: 24
            width: 48; height: 48; radius: M3.sq ? 0 : (bkm.pressed ? 16 : 24)
            Behavior on radius { NumberAnimation { duration: 160 } }
            color: M3.mac ? (bkm.containsMouse ? M3.insetHover : M3.inset) : bkm.containsMouse ? M3.surfaceHighest : M3.surfaceHigh
            opacity: win.page === 0 && win.hist.length === 0 ? 0.35 : 1
            Icon { anchors.centerIn: parent; name: "arrow_back"; glyph: "\uf060"; size: 20; color: M3.ink }
            MouseArea { id: bkm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.goBack() }
        }
        // where you are: Home > the group (a click on Home goes there)
        Row {
            id: overline
            x: backBtn.x + backBtn.width + 16
            y: 18
            spacing: 6
            T { text: I18n.t("Home").toUpperCase(); font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 1.2; color: hm1.containsMouse ? M3.primary : M3.ink
                MouseArea { id: hm1; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.page = 0 } }
            T { visible: win.curRailIdx > 0; text: "\u203a"; font.pixelSize: 13; font.weight: Font.Bold; color: M3.inkDim }
            T { visible: win.curRailIdx > 0; text: I18n.t(win.curRail.name).toUpperCase(); font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 1.2; color: M3.ink }
        }
        T {
            id: pageTitle
            kind: "title"
            x: overline.x - 2
            y: 34
            text: win.pages[win.page] ? I18n.t(win.pages[win.page].name) : ""
            font.pixelSize: 36
            font.weight: Font.Medium
            width: Math.max(80, (motionSeg.visible ? motionSeg.x : searchBox.x) - x - 20)
            elide: Text.ElideRight
        }

        Rectangle {
            id: closeBtn
            width: 40
            height: 40
            radius: M3.sq ? 0 : (20)
            anchors.right: parent.right
            anchors.rightMargin: 18
            y: 22
            color: M3.mac ? (closeMouse.containsMouse ? M3.errorContainer : M3.inset) : closeMouse.containsMouse ? M3.surfaceHighest : M3.surfaceHigh
            Behavior on color { ColorAnimation { duration: 140 } }
            Icon { anchors.centerIn: parent; name: "close"; glyph: "\u00d7"; size: 19; color: M3.mac && closeMouse.containsMouse ? M3.inkErrorC : M3.ink }
            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.closeNow()
            }
        }

        // Expressive or Standard motion, right here (Motion > Feel)
        Rectangle {
            id: motionSeg
            visible: parent.width > 980
            anchors.right: searchBox.left
            anchors.rightMargin: 10
            y: 22
            height: 40
            width: msRow.implicitWidth + 8
            radius: M3.sq ? 0 : (20)
            color: M3.mac ? M3.inset : M3.surfaceHigh
            Row {
                id: msRow
                x: 4; anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [{ v: "expressive", t: "Expressive", s: "bolt", g: "\uf0e7" }, { v: "standard", t: "Standard", s: "", g: "" }]
                    Rectangle {
                        id: mo
                        required property var modelData
                        readonly property bool on: Prefs.motion === modelData.v
                        height: 32; radius: M3.sq ? 0 : (16)
                        width: moR.implicitWidth + 24
                        color: M3.mac ? (on ? M3.selection : mom.containsMouse ? M3.insetHover : "transparent") : on ? M3.primary : (mom.containsMouse ? M3.surfaceHighest : "transparent")
                        Behavior on color { ColorAnimation { duration: 160 } }
                        Row {
                            id: moR
                            anchors.centerIn: parent
                            spacing: 6
                            Icon { visible: mo.modelData.s !== ""; anchors.verticalCenter: parent.verticalCenter; name: mo.modelData.s; glyph: mo.modelData.g; size: 15; color: mo.on ? M3.selectionInk : M3.inkDim }
                            T { anchors.verticalCenter: parent.verticalCenter; text: I18n.t(mo.modelData.t); font.pixelSize: 13; font.weight: Font.Medium; color: mo.on ? M3.selectionInk : M3.ink }
                        }
                        MouseArea { id: mom; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Prefs.setMotion(mo.modelData.v) }
                    }
                }
            }
        }

        // ---------- search anything (a search bar; results drop down under it) ----------
        Rectangle {
            id: searchBox
            anchors.right: closeBtn.left
            anchors.rightMargin: 10
            y: 22
            width: Math.min(250, Math.max(160, parent.width * 0.22))
            height: 40
            radius: M3.sq ? 0 : (20)
            color: M3.mac ? (searchIn.activeFocus ? M3.insetHover : M3.inset) : searchIn.activeFocus ? M3.surfaceHighest : M3.surfaceHigh
            border.width: M3.mac && searchIn.activeFocus ? 2 : 0
            border.color: M3.selection
            Behavior on color { ColorAnimation { duration: 160 } }
            Icon { name: "search"; glyph: "\uf002"; size: 17; x: 12; anchors.verticalCenter: parent.verticalCenter; color: searchIn.activeFocus ? M3.primary : M3.inkDim }
            TextInput {
                id: searchIn
                objectName: "searchIn"
                x: 42; width: parent.width - 74
                anchors.verticalCenter: parent.verticalCenter
                color: M3.ink
                font.family: Fonts.family("body")
                font.pixelSize: 13
                clip: true
                selectByMouse: true
                onTextChanged: { if (activeFocus) Sfx.play("type"); win.runSearch(text) }
                Keys.onDownPressed: win.searchSel = Math.min(win.searchSel + 1, win.results.length - 1)
                Keys.onUpPressed: win.searchSel = Math.max(0, win.searchSel - 1)
                Keys.onReturnPressed: win.openResult(win.results[win.searchSel])
                Keys.onEnterPressed: win.openResult(win.results[win.searchSel])
                Keys.onEscapePressed: { text = ""; card.forceActiveFocus() }
            }
            T {
                x: 42; anchors.verticalCenter: parent.verticalCenter
                visible: searchIn.text.length === 0
                text: I18n.t("Search settings")
                color: M3.inkDim; font.pixelSize: 13
            }
            Rectangle {
                visible: searchIn.text.length > 0
                width: 24; height: 24; radius: M3.sq ? 0 : (12)
                anchors.right: parent.right; anchors.rightMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                color: clrM.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                T { anchors.centerIn: parent; text: "×"; font.pixelSize: 15; color: M3.inkDim }
                MouseArea { id: clrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: searchIn.text = "" }
            }
            MouseArea { anchors.fill: parent; z: -1; cursorShape: Qt.IBeamCursor; onClicked: searchIn.forceActiveFocus() }
        }

        // ================= tabs: the pages of this group =================
        Item {
            id: tabs
            readonly property var list: win.curRail.pages
            visible: list.length > 1
            x: pane.x + 14
            y: pane.y + 12
            width: pane.width - 28
            height: visible ? 44 : 0
            // many tabs (or a narrow window): they scroll sideways, the open one is kept in view
            Flickable {
                id: tabFlick
                anchors.fill: parent
                clip: true
                contentWidth: tabRow.width
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                Behavior on contentX { NumberAnimation { duration: M3.d(320); easing.type: Easing.OutCubic } }
                onWidthChanged: Qt.callLater(function() { tabFlick.keep(tabPill.it) })
                function keep(it) {
                    if (!it || contentWidth <= width) { contentX = 0; return }
                    contentX = Math.max(0, Math.min(contentWidth - width, it.x - (width - it.width) / 2))
                }
            // the pill under the open tab slides to it and stretches on the way
            Rectangle {
                id: tabPill
                // (the width of the row changes when its tabs are made: look again then)
                readonly property var it: {
                    const k = tabs.list.indexOf(win.page)
                    return tabRow.width >= 0 && k >= 0 && k < tabRow.children.length ? tabRow.children[k] : null
                }
                x: tabRow.x + (it ? it.x : 0)
                width: it ? it.width : 0
                y: 4
                height: 36
                radius: M3.sq ? 0 : (18)
                color: M3.mac ? M3.selection : M3.secondaryContainer
                onItChanged: Qt.callLater(function() { tabFlick.keep(tabPill.it) })
                Behavior on x { NumberAnimation { duration: M3.d(M3.bouncy ? 440 : 340); easing.type: M3.bouncy ? Easing.OutBack : Easing.OutCubic; easing.overshoot: 1.2 * Prefs.bounce } }
                Behavior on width { NumberAnimation { duration: M3.d(M3.bouncy ? 440 : 340); easing.type: M3.bouncy ? Easing.OutBack : Easing.OutCubic; easing.overshoot: 1.2 * Prefs.bounce } }
            }
            Row {
                id: tabRow
                x: 0
                height: 44
                spacing: 2
                Repeater {
                    model: tabs.list
                    delegate: Item {
                        id: tb
                        readonly property bool on: win.page === modelData
                        width: tbt.implicitWidth + 36
                        height: 44
                        Rectangle { x: 0; y: 4; width: parent.width; height: 36; radius: M3.sq ? 0 : (18); color: tbm.containsMouse && !tb.on ? (M3.mac ? M3.insetHover : M3.surfaceHigh) : "transparent"
                            Behavior on color { ColorAnimation { duration: 140 } } }
                        T {
                            id: tbt
                            anchors.centerIn: parent
                            text: I18n.t(win.pages[modelData].name)
                            font.pixelSize: 14
                            font.weight: tb.on ? Font.DemiBold : Font.Medium
                            color: tb.on ? (M3.mac ? M3.selectionInk : M3.inkSecondaryC) : M3.inkDim
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        MouseArea { id: tbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.page = modelData }
                    }
                }
            }
            }
        }

        Item {
            id: pagesHolder
            x: pane.x
            y: tabs.visible ? pane.y + 62 : pane.y + 10
            width: pane.width
            height: pane.y + pane.height - y - 8
            clip: true


            PageSlot { nav: win; idx: 0; cur: win.page; page: "HomePage.qml" }
            PageSlot { nav: win; idx: 1; cur: win.page; page: "SoundsPage.qml" }
            PageSlot { nav: win; idx: 2; cur: win.page; page: "BarPage.qml" }
            PageSlot { nav: win; idx: 3; cur: win.page; page: "BarLayoutPage.qml" }
            PageSlot { nav: win; idx: 4; cur: win.page; page: supported.komorebi ? "KomorebiPage.qml" : "" }
            PageSlot { nav: win; idx: 36; cur: win.page; page: supported.rules ? "WindowRulesPage.qml" : "" }
            PageSlot { nav: win; idx: 16; cur: win.page; page: supported.gaming ? "GamingPage.qml" : "" }
            PageSlot { nav: win; idx: 5; cur: win.page; page: supported.recorder ? "RecorderPage.qml" : "" }
            PageSlot { nav: win; idx: 6; cur: win.page; page: "IslandPage.qml" }
            PageSlot { nav: win; idx: 7; cur: win.page; page: "RofiPage.qml" }
            PageSlot { nav: win; idx: 9; cur: win.page; page: supported.cursors ? "CursorsPage.qml" : "" }
            PageSlot { nav: win; idx: 10; cur: win.page; page: "NotificationsPage.qml" }
            PageSlot { nav: win; idx: 14; cur: win.page; page: "InterfacePage.qml" }
            PageSlot { nav: win; idx: 17; cur: win.page; page: "AboutPage.qml" }
            PageSlot { nav: win; idx: 41; cur: win.page; page: supported.care ? "CarePage.qml" : "" }
            PageSlot { nav: win; idx: 35; cur: win.page; page: supported.update ? "UpdatePage.qml" : "" }
            PageSlot { nav: win; idx: 18; cur: win.page; page: "WallpaperPage.qml" }
            PageSlot { nav: win; idx: 43; cur: win.page; page: "ProfilesPage.qml" }
            PageSlot { nav: win; idx: 12; cur: win.page; page: "DesktopPage.qml" }
            PageSlot { nav: win; idx: 42; cur: win.page; page: "VibePage.qml" }
            PageSlot { nav: win; idx: 19; cur: win.page; page: "FontsPage.qml" }
            PageSlot { nav: win; idx: 20; cur: win.page; page: "MotionPage.qml" }
            PageSlot { nav: win; idx: 34; cur: win.page; page: "ThemesPage.qml" }
            PageSlot { nav: win; idx: 21; cur: win.page; page: "ColorsPage.qml" }
            PageSlot { nav: win; idx: 22; cur: win.page; page: "ComponentsPage.qml" }
            PageSlot { nav: win; idx: 24; cur: win.page; page: "ShapesPage.qml" }
            PageSlot { nav: win; idx: 25; cur: win.page; page: "WindowsPage.qml" }
            PageSlot { nav: win; idx: 26; cur: win.page; page: "RegionPage.qml" }
            PageSlot { nav: win; idx: 29; cur: win.page; page: "LookFeelPage.qml" }
            PageSlot { nav: win; idx: 30; cur: win.page; page: "KeybindsPage.qml" }
            PageSlot { nav: win; idx: 31; cur: win.page; page: "LanguagesPage.qml" }
            PageSlot { nav: win; idx: 45; cur: win.page; page: "BarStylesPage.qml" }
        }

        // results: the setting, and where it is (page > section)
        Rectangle {
            id: resultBox
            visible: searchIn.text.length > 0
            z: 50
            x: searchBox.x + searchBox.width - width
            y: searchBox.y + searchBox.height + 8
            width: 380
            height: Math.min(parent.height - y - 20, Math.max(64, resultList.contentHeight + 16))
            radius: M3.sq ? 0 : (M3.rL)
            color: M3.surfaceHigh
            border.width: 1
            border.color: M3.outlineVariant
        ListView {
            id: resultList
            x: 8; y: 8
            width: parent.width - 16
            height: parent.height - 16
            clip: true
            model: win.results
            currentIndex: win.searchSel
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                width: resultList.width
                height: 50
                radius: M3.sq ? 0 : (11)
                color: index === win.searchSel ? Qt.rgba(1, 1, 1, 0.09) : (rm.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent")
                Column {
                    x: 12; width: parent.width - 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    T { text: modelData.label; font.pixelSize: 13; font.bold: index === win.searchSel; width: parent.width; elide: Text.ElideRight }
                    T {
                        text: modelData.kind === "page" ? I18n.t("Page") : (modelData.pageName + (modelData.section && modelData.section !== modelData.label ? I18n.t("  \u203a  ") + modelData.section : ""))
                        font.pixelSize: 11; color: M3.inkDim; width: parent.width; elide: Text.ElideRight
                    }
                }
                MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onEntered: win.searchSel = index; onClicked: win.openResult(modelData) }
            }
            T {
                visible: win.results.length === 0
                y: 14; x: 8; width: parent.width - 16
                text: I18n.t("Nothing found. Try other words, like \"blur\" or \"bar position\".")
                wrapMode: Text.WordWrap
                font.pixelSize: 12; color: M3.inkDim
            }
        }
        }


        Tour {
            id: tour
            objectName: "tour"
            onFinished: card.forceActiveFocus()
            nav: win
            steps: [
                { title: I18n.t("Welcome to DarkShadow's Shell"), art: "welcome", icon: "waving_hand", page: 0,
                  body: I18n.t("Press Enter or use the arrow keys to explore your desktop and Settings. Press Esc to end the tour.") },
                { title: I18n.t("The Dynamic island"), art: "island", spot: "island", icon: "smart_display",
                  body: I18n.t("The island on the bar shows the time and weather. It expands for music, volume changes, workspaces and notifications.") },
                { title: I18n.t("Click the island for more"), art: "islandCard", spot: "island", icon: "touch_app",
                  body: I18n.t("Open the island for Today, System, About and Music. You can change what a click opens in the Dynamic island tab.") },
                { title: I18n.t("Find anything"), r: 15, icon: "search",
                  body: I18n.t("Search for a setting such as the bar position, then select a result to open it."),
                  rect: function() { return { x: searchBox.x - 5, y: searchBox.y - 5, w: searchBox.width + 10, h: searchBox.height + 10 } } },
                { title: I18n.t("Every part has a place"), r: 18, icon: "menu",
                  body: I18n.t("Choose a group on the left. Its tabs appear at the top."),
                  rect: function() { return { x: navFlick.x - 6, y: navFlick.y - 6, w: navFlick.width + 12, h: Math.min(navFlick.height, railCol.height) + 12 } } },
                { title: I18n.t("Bar & launcher"), page: 2, r: 14, icon: "toolbar",
                  body: I18n.t("Choose the bar position and modules, adjust the island and set up the app launcher."),
                  rect: function() { return win.railRect(2) } },
                { title: I18n.t("Wallpaper and colors"), page: 18, r: 14, icon: "wallpaper",
                  body: I18n.t("Pick a wallpaper here. In Appearance you can adjust fonts, shapes and components."),
                  rect: function() { return win.railRect(18) } },
                { title: I18n.t("Desktop: Look & Feel and widgets"), page: 29, r: 14, icon: "desktop_windows",
                  body: I18n.t("Open Widgets to add a clock, weather, music and more to your desktop."),
                  rect: function() { return win.railRect(29) } },
                { title: I18n.t("Every key in one place"), page: 30, r: 20, icon: "keyboard", art: "keys",
                  body: I18n.t("Find or change your shortcuts under System in Keybinds. Win is the key with the Windows logo."),
                  rect: function() { return win.rectOf(pagesHolder, 4) } },
                { title: I18n.t("That's it!"), r: 20, icon: "celebration",
                  body: I18n.t("To see this tour again, open System, choose Keybinds and select Show me around."),
                  rect: function() { return { x: closeBtn.x - 6, y: closeBtn.y - 6, w: closeBtn.width + 12, h: closeBtn.height + 12 } } }
            ]
        }

        // the click sound for everything clickable in Settings (Sfx & sounds)
        SfxTap {}

        T {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 24
            text: win.status
            color: M3.inkDim
            font.pixelSize: 12
        }
    }
}
