import QtQuick
import PonieShell.Backend 1.0

// Widget lifecycle and editor commands from rice-desktop/shell.qml @ f311fd2.
Item {
    id: root
    required property var host
    property var dockRef
    property var cfg: ConfigBackend.desktopConfig
    readonly property int sw: host.screenW
    readonly property int sh: host.screenH
    readonly property bool locked: false
    readonly property bool busy: WmBackend.tiled
    readonly property bool hideWidgets: (cfg.autoHide === true || Look.lite) && busy && !editing
    readonly property bool wantsStats: !hideWidgets && (on("resources") || on("gauge") || on("trio") || on("storage"))
    readonly property var stats: {
        const s = StatsBackend.stats
        return {cpu: Math.round(s.cpu.usage), ram: Math.round(s.mem.pct), gpu: s.gpu.usage,
                temp: s.cpu.temp, gtemp: s.gpu.temp, ramu: (s.mem.used / 1073741824).toFixed(1)}
    }
    Timer {
        interval: 1500; repeat: true; triggeredOnStart: true
        running: root.wantsStats && (root.on("resources") || root.on("trio") || (root.on("gauge") && root.wc("gauge").metric === "gpu"))
        onTriggered: StatsBackend.sampleGpu()
    }
    property string wallpaper: ConfigBackend.wallpapers.currentUrl()
    Connections {
        target: ConfigBackend.wallpapers
        function onChanged() { root.wallpaper = ConfigBackend.wallpapers.currentUrl() }
    }
    Connections {
        target: ConfigBackend
        function onDesktopChanged() { root.cfg = ConfigBackend.desktopConfig }
    }
    function ds(args) {
        ConfigBackend.desktopCommand(args)
        cfg = ConfigBackend.desktopConfig
    }
    readonly property string placement: cfg.clock && cfg.clock.placement ? cfg.clock.placement : "draggable"

    function wc(id) { return cfg.widgets && cfg.widgets[id] ? cfg.widgets[id] : ({}) }
    function on(id) { return wc(id).enabled === true }
    // ---------------- widget editor ----------------
    readonly property bool editing: cfg.editing === true
    // every widget there is (one frame each in Edit mode); free = free width and height instead of scaling
    readonly property var allWidgets: [
        { id: "visualizer", name: "Visualizer", icon: "\udb85\udc7d", free: true,
          styles: [["bars", "Bars"], ["mirror", "Mirror"], ["wave", "Wave"], ["dots", "Dots"], ["liquid", "Liquid"], ["orb", "Orb"]],
          optKey: "color", opts: [["accent", "Theme color"], ["gradient", "Gradient"], ["rainbow", "Rainbow"], ["mono", "White / black"]], optDefault: "accent" },
        { id: "clock", name: "Clock", icon: "\uf017", styles: [["expressive", "Expressive"], ["stacked", "Stacked"], ["shape", "Shape"], ["analog", "Analog"]] },
        { id: "media", name: "Music", icon: "\uf001", card: true },
        { id: "weather", name: "Weather", icon: "\uf0c2", card: true },
        { id: "calendar", name: "Calendar", icon: "\uf073", card: true },
        { id: "usercard", name: "User", icon: "\uf007", card: true },
        { id: "resources", name: "CPU & RAM", icon: "\uf2db", card: true },
        { id: "battery", name: "Battery", icon: "\uf240", card: true },
        { id: "todo", name: "To-do", icon: "\uf14a", card: true },
        { id: "focus", name: "Focus", icon: "\uf017", card: true },
        { id: "notes", name: "Note", icon: "\uf249", card: true },
        { id: "gauge", name: "Gauge", icon: "\uf4bc", card: true,
          styles: [["water", "Water"], ["pentagon", "Pentagon"], ["cookie", "Cookie"], ["flower", "Flower"], ["clover", "Clover"], ["hexagon", "Hexagon"], ["sun", "Sun"], ["circle", "Circle"]],
          optKey: "metric", opts: [["cpu", "CPU"], ["ram", "RAM"], ["gpu", "GPU"], ["battery", "Battery"]], optDefault: "cpu" },
        { id: "sky", name: "Sky", icon: "\uf0c2", card: true },
        { id: "nowring", name: "Now playing", icon: "\uf001", card: true },
        { id: "player", name: "Player", icon: "\uf144", card: true },
        { id: "playpill", name: "Play button", icon: "\uf04b", card: true },
        { id: "lyrics", name: "Lyrics", icon: "\uf075", card: true },
        { id: "storage", name: "Storage", icon: "\uf0a0", card: true },
        { id: "trio", name: "CPU · GPU · RAM", icon: "\uf2db", card: true },
        { id: "forecast", name: "Forecast", icon: "\uf0c2", card: true },
        { id: "wpills", name: "Weather pills", icon: "\uf0c2", card: true },
        { id: "progress", name: "Progress", icon: "\uf252", card: true },
        { id: "music", name: "Music card", icon: "\uf001", card: true },
        { id: "datepill", name: "Date & time", icon: "\uf017", card: true },
        { id: "date", name: "Date", icon: "\uf073", card: true,
          styles: [["flower", "Flower"], ["cookie", "Cookie"], ["clover", "Clover"], ["sun", "Sun"], ["square", "Square"], ["circle", "Circle"]] }
    ]
    // V4.93: widgets that were nearly the same are one widget with styles now (its style is which of them shows):
    // [style, widget, name]. A widget of a family that was on stays on; changing the style swaps it in place.
    readonly property var families: ({
        media: [["card", "media", "Card"], ["big", "music", "Big card"], ["ring", "nowring", "Ring"], ["player", "player", "Player"], ["button", "playpill", "Button"]],
        weather: [["card", "weather", "Card"], ["sky", "sky", "Sky"], ["forecast", "forecast", "Forecast"], ["pills", "wpills", "Pills"]],
        resources: [["bars", "resources", "Bars"], ["rings", "trio", "Rings"]],
        date: [["flower", "date", "Flower"], ["cookie", "date", "Cookie"], ["clover", "date", "Clover"], ["sun", "date", "Sun"], ["square", "date", "Square"],
               ["circle", "date", "Circle"], ["pill", "datepill", "Pill"]]
    })
    function famOf(id) { for (const k in families) for (let i = 0; i < families[k].length; i++) if (families[k][i][1] === id || k === id) return k; return "" }
    function rawInfo(id) { for (let i = 0; i < allWidgets.length; i++) if (allWidgets[i].id === id) return allWidgets[i]; return null }
    function famEntry(k, name, icon) { return { id: k, name: name, icon: icon, card: true, styles: families[k].map(function(f) { return [f[0], f[2]] }) } }
    // what the editor's list offers (15 instead of 23)
    readonly property var catalog: [rawInfo("visualizer"), rawInfo("clock"), famEntry("media", "Music", "\uf001"), rawInfo("lyrics"),
        famEntry("weather", "Weather", "\uf0c2"), rawInfo("calendar"), famEntry("date", "Date", "\uf073"), famEntry("resources", "System", "\uf2db"),
        rawInfo("gauge"), rawInfo("progress"), rawInfo("storage"), rawInfo("battery"), rawInfo("todo"), rawInfo("focus"), rawInfo("notes"), rawInfo("usercard")]
    // what a widget is in the editor (a member of a family: the family, with its styles)
    function infoOf(id) { const f = famOf(id); if (f !== "") return catalog.filter(function(c) { return c.id === f })[0]; return rawInfo(id) }
    // the widget of a family that is on ("" when none)
    function memberOn(k) { const l = families[k] || []; for (let i = 0; i < l.length; i++) if (on(l[i][1])) return l[i][1]; return "" }
    property var wins: ({})
    function reg(id, w) { const n = Object.assign({}, wins); n[id] = w; wins = n }
    function unreg(id) { if (!wins[id]) return; const n = Object.assign({}, wins); delete n[id]; wins = n }
    function enabledOf(id) { return id === "clock" ? !!(cfg.clock && cfg.clock.enabled === true) : (families[id] ? memberOn(id) !== "" : on(id)) }
    function styleOf(id) {
        const f = famOf(id)
        if (f !== "") {
            const mid = families[id] ? memberOn(id) : id
            if (mid !== "date") { const m = families[f].filter(function(x) { return x[1] === mid })[0]; return m ? m[0] : families[f][0][0] }
            id = "date"                 // the date: its shape is its own style
        }
        const w = wins[id]
        if (w && w.sty) return w.sty
        if (id !== "clock" && wc(id).style) return wc(id).style
        return id === "clock" ? (cfg.clock && cfg.clock.style ? cfg.clock.style : "expressive") : (id === "visualizer" ? "bars" : (id === "gauge" ? "pentagon" : (id === "date" ? "flower" : "")))
    }
    // the second choice of a widget (visualizer color, clock font)
    function optOf(id, key, dflt) {
        const w = wins[id]
        if (id === "clock") return cfg.clock && cfg.clock[key] ? cfg.clock[key] : dflt
        if (w && key === "color" && w.vcolor) return w.vcolor
        return wc(id)[key] ? wc(id)[key] : dflt
    }
    function setOpt(id, key, v) {
        const w = wins[id]
        if (w && key === "color") w.vcolor = v
        patch(id, (function() { const o = {}; o[key] = v; return o })())
        wset(id, key, v)
    }
    // optimistic local change, the file follows a moment later
    function patch(id, obj) {
        const c = JSON.parse(JSON.stringify(cfg))
        if (id === "clock") c.clock = Object.assign(c.clock || {}, obj)
        else { c.widgets = c.widgets || {}; c.widgets[id] = Object.assign(c.widgets[id] || {}, obj) }
        cfg = c
    }
    function saveGeom(id) {
        const w = wins[id]
        if (!w) return
        const free = id === "visualizer"
        patch(id, free ? { x: Math.round(w.px), y: Math.round(w.py), w: Math.round(w.fw), h: Math.round(w.fh) }
                       : { x: Math.round(w.px), y: Math.round(w.py), scale: Math.round(w.sc * 1000) / 1000 })
        ds(["geom", id, Math.round(w.px), Math.round(w.py), free ? "-" : (Math.round(w.sc * 1000) / 1000), free ? Math.round(w.fw) : "-", free ? Math.round(w.fh) : "-"])
    }
    function wset(id, key, val) { ds(["wset", id, key, val]) }
    function setStyle(id, v) {
        // a family: the widget of that style takes the place of the one that was there; its id comes back
        const f = famOf(id)
        if (f !== "") {
            const to = families[f].filter(function(x) { return x[0] === v })[0]
            if (!to) return id
            const cur = families[id] ? memberOn(id) : id
            if (to[1] !== cur && cur !== "") {
                const cw = wins[cur], g = wc(cur)
                const x = cw ? Math.round(cw.px) : g.x, y = cw ? Math.round(cw.py) : g.y
                removeWidget(cur, true)
                patch(to[1], { enabled: true, x: x, y: y })
                ds(["widget", to[1], "on"])
                if (x !== undefined) ds(["geom", to[1], x, y])
            } else if (cur === "") addWidget(to[1], true)
            if (to[1] === "date") { const dw = wins.date; if (dw) dw.sty = v; patch("date", { style: v }); wset("date", "style", v) }
            return to[1]
        }
        const w = wins[id]
        if (w) w.sty = v
        if (id === "clock") { patch("clock", { style: v }); ds(["clock", "style", v]) }
        else { patch(id, { style: v }); wset(id, "style", v) }
        return id
    }
    // raw: that very widget (a family's key is also the id of one of its widgets: "media", "weather", "resources",
    // "date"; without raw that one called itself without end and no widget of those families could be added)
    function addWidget(id, raw) {
        if (!raw && families[id]) { if (memberOn(id) === "") addWidget(families[id][0][1], true); return }
        const w = wins[id]
        let geo = {}
        if (w && id !== "visualizer" && !(id === "clock" ? (cfg.clock && cfg.clock.x !== undefined) : (wc(id).x !== undefined))) {
            // a new widget lands in the middle of the screen
            geo = { x: Math.round((sw - w.dispW) / 2), y: Math.round((sh - w.dispH) / 2) }
        }
        if (id === "clock") { patch("clock", Object.assign({ enabled: true, placement: "draggable" }, geo)); ds(["clock", "enabled", "on"]) }
        else { patch(id, Object.assign({ enabled: true }, geo)); ds(["widget", id, "on"]) }
        if (geo.x !== undefined) ds(["geom", id, geo.x, geo.y])
    }
    function removeWidget(id, raw) {
        if (!raw && families[id]) { families[id].forEach(function(m) { if (on(m[1])) removeWidget(m[1], true) }); return }
        if (id === "clock") { patch("clock", { enabled: false }); ds(["clock", "enabled", "off"]) }
        else { patch(id, { enabled: false }); ds(["widget", id, "off"]) }
    }
    function resetWidget(id) {
        const w = wins[id]
        ds(["reset-widget", id])
        if (w) { w.sc = 1; w.op = 1; w.bgv = 1; w.flp = false; w.px = w.defX; w.py = w.defY; w.fw = w.defW; w.fh = w.defH }
    }
    function resetAll() { ds(["reset-pos"]) }
    function finishEditing() { ds(["edit", "off"]) }
    WallLum { path: root.wallpaper; sw: root.sw; sh: root.sh }
    Loader {
        active: !!(root.cfg.clock && root.cfg.clock.enabled === true && (root.cfg.clock.onlyLocked !== true || root.locked || root.editing))
        sourceComponent: WidgetWindow {
            host: root.host
            id: clockWin
            wid: "clock"
            wc: root.placement === "draggable" ? (root.cfg.clock ? root.cfg.clock : ({})) : ({})
            draggable: root.placement === "draggable"
            editing: root.editing
            hidden: root.hideWidgets
            widgetActive: !!(root.cfg.clock && root.cfg.clock.enabled === true && (root.cfg.clock.onlyLocked !== true || root.locked || root.editing))
            bw: root.sw
            bh: root.sh
            cw: clk.natW
            ch: clk.natH
            // never moved: in the middle, a little above the center of the screen
            defX: root.placement === "draggable" || clk.fx < 0 ? Math.round((root.sw - cw) / 2) : Math.round(Math.max(30, Math.min(root.sw - cw - 30, clk.fx * root.sw - cw / 2)))
            defY: root.placement === "draggable" || clk.fy < 0 ? Math.round(root.sh * 0.23) : Math.round(Math.max(60, Math.min(root.sh - ch - 30, clk.fy * root.sh - ch / 2)))
            Component.onCompleted: root.reg("clock", clockWin)
            Component.onDestruction: root.unreg(wid)
            ClockWidget {
                id: clk
                anchors.fill: parent
                clockStyle: clockWin.sty !== "" ? clockWin.sty : (root.cfg.clock && root.cfg.clock.style ? root.cfg.clock.style : "expressive")
                mode: root.placement
                wallpaper: root.wallpaper
                bw: root.sw
                bh: root.sh
                pal: clockWin.pal
                fontKey: root.cfg.clock && root.cfg.clock.font ? root.cfg.clock.font : "default"
            }
        }
    }

    // ---- widgets (positions, sizes and looks come from the widget editor)
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("weather")
        sourceComponent: WidgetWindow {
            host: root.host
            id: weatherWin
            wid: "weather"; wc: root.wc("weather"); widgetActive: root.on("weather"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 300; ch: 120; defX: 40; defY: 370
            Component.onCompleted: root.reg(wid, weatherWin)
            Component.onDestruction: root.unreg(wid)
            WeatherWidget { anchors.fill: parent; pal: weatherWin.pal; running: root.on("weather") && !root.hideWidgets; bg: weatherWin.bgv }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("media")
        sourceComponent: WidgetWindow {
            host: root.host
            id: mediaWin
            wid: "media"; wc: root.wc("media"); widgetActive: root.on("media"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 400; ch: 120; defX: root.sw - 440; defY: 60
            Component.onCompleted: root.reg(wid, mediaWin)
            Component.onDestruction: root.unreg(wid)
            MediaWidget { anchors.fill: parent; pal: mediaWin.pal; bg: mediaWin.bgv; running: root.on("media") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("calendar")
        sourceComponent: WidgetWindow {
            host: root.host
            id: calWin
            wid: "calendar"; wc: root.wc("calendar"); widgetActive: root.on("calendar"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 340; ch: 340; defX: root.sw - 380; defY: 200
            Component.onCompleted: root.reg(wid, calWin)
            Component.onDestruction: root.unreg(wid)
            CalendarWidget { anchors.fill: parent; pal: calWin.pal; bg: calWin.bgv }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("usercard")
        sourceComponent: WidgetWindow {
            host: root.host
            id: userWin
            wid: "usercard"; wc: root.wc("usercard"); widgetActive: root.on("usercard"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 340; ch: 120; defX: root.sw - 380; defY: 560
            Component.onCompleted: root.reg(wid, userWin)
            Component.onDestruction: root.unreg(wid)
            UserCard { anchors.fill: parent; pal: userWin.pal; bg: userWin.bgv }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("resources")
        sourceComponent: WidgetWindow {
            host: root.host
            id: resWin
            wid: "resources"; wc: root.wc("resources"); widgetActive: root.on("resources"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 160; ch: 380; defX: 40; defY: root.sh - 440
            Component.onCompleted: root.reg(wid, resWin)
            Component.onDestruction: root.unreg(wid)
            ResourcesWidget { st: root.stats; anchors.fill: parent; pal: resWin.pal; running: root.on("resources") && !root.hideWidgets; bg: resWin.bgv }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("battery")
        sourceComponent: WidgetWindow {
            host: root.host
            id: batWin
            wid: "battery"; wc: root.wc("battery"); widgetActive: root.on("battery"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 280; ch: 110; defX: 40; defY: 520
            Component.onCompleted: root.reg(wid, batWin)
            Component.onDestruction: root.unreg(wid)
            BatteryWidget { anchors.fill: parent; pal: batWin.pal; running: root.on("battery") && !root.hideWidgets; bg: batWin.bgv }
        }
    }
    // to-do list, focus timer, note (click them to type)
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("todo")
        sourceComponent: WidgetWindow {
            host: root.host
            id: todoWin
            wid: "todo"; wc: root.wc("todo"); widgetActive: root.on("todo"); editing: root.editing; hidden: root.hideWidgets; keys: true; typing: todoW.typing
            bw: root.sw; bh: root.sh; cw: 330; ch: 390; defX: 440; defY: 200
            Component.onCompleted: root.reg(wid, todoWin)
            Component.onDestruction: root.unreg(wid)
            TodoWidget { id: todoW; anchors.fill: parent; pal: todoWin.pal; running: root.on("todo") && !root.hideWidgets; bg: todoWin.bgv }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("focus")
        sourceComponent: WidgetWindow {
            host: root.host
            id: focusWin
            wid: "focus"; wc: root.wc("focus"); widgetActive: root.on("focus"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 260; ch: 300; defX: 800; defY: 200
            Component.onCompleted: root.reg(wid, focusWin)
            Component.onDestruction: root.unreg(wid)
            FocusWidget {
                bar: root.host
                anchors.fill: parent; pal: focusWin.pal; bg: focusWin.bgv
                focusMin: root.wc("focus").focus !== undefined ? root.wc("focus").focus : 25
                onSetFocus: function(m) { root.patch("focus", { focus: m }); root.wset("focus", "focus", m) }
            }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("notes")
        sourceComponent: WidgetWindow {
            host: root.host
            id: notesWin
            wid: "notes"; wc: root.wc("notes"); widgetActive: root.on("notes"); editing: root.editing; hidden: root.hideWidgets; keys: true; typing: notesW.typing
            bw: root.sw; bh: root.sh; cw: 300; ch: 260; defX: 800; defY: 540
            Component.onCompleted: root.reg(wid, notesWin)
            Component.onDestruction: root.unreg(wid)
            NotesWidget { id: notesW; anchors.fill: parent; pal: notesWin.pal; bg: notesWin.bgv }
        }
    }
    // audio visualizer: see-through, at the bottom of the screen by default, never takes clicks
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("gauge")
        sourceComponent: WidgetWindow {
            host: root.host
            id: gaugeWin
            wid: "gauge"; wc: root.wc("gauge"); widgetActive: root.on("gauge"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 220; ch: 220; defX: 40; defY: 140
            Component.onCompleted: root.reg(wid, gaugeWin)
            Component.onDestruction: root.unreg(wid)
            GaugeWidget { st: root.stats; anchors.fill: parent; pal: gaugeWin.pal; bg: gaugeWin.bgv; running: root.on("gauge") && !root.hideWidgets
                shape: gaugeWin.sty !== "" ? gaugeWin.sty : (root.wc("gauge").style || "pentagon")
                metric: root.optOf("gauge", "metric", "cpu") }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("date")
        sourceComponent: WidgetWindow {
            host: root.host
            id: dateWin
            wid: "date"; wc: root.wc("date"); widgetActive: root.on("date"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 190; ch: 190; defX: 290; defY: 140
            Component.onCompleted: root.reg(wid, dateWin)
            Component.onDestruction: root.unreg(wid)
            DateWidget { anchors.fill: parent; pal: dateWin.pal; bg: dateWin.bgv; running: root.on("date") && !root.hideWidgets
                shape: dateWin.sty !== "" ? dateWin.sty : (root.wc("date").style || "flower") }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("sky")
        sourceComponent: WidgetWindow {
            host: root.host
            id: skyWin
            wid: "sky"; wc: root.wc("sky"); widgetActive: root.on("sky"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 220; ch: 220; defX: 40; defY: 60
            Component.onCompleted: root.reg(wid, skyWin)
            Component.onDestruction: root.unreg(wid)
            SkyWidget { anchors.fill: parent; pal: skyWin.pal; bg: skyWin.bgv; running: root.on("sky") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("nowring")
        sourceComponent: WidgetWindow {
            host: root.host
            id: nowringWin
            wid: "nowring"; wc: root.wc("nowring"); widgetActive: root.on("nowring"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 210; ch: 210; defX: 380; defY: 380
            Component.onCompleted: root.reg(wid, nowringWin)
            Component.onDestruction: root.unreg(wid)
            NowRingWidget { anchors.fill: parent; pal: nowringWin.pal; bg: nowringWin.bgv; running: root.on("nowring") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("player")
        sourceComponent: WidgetWindow {
            host: root.host
            id: playerWin
            wid: "player"; wc: root.wc("player"); widgetActive: root.on("player"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 320; ch: 380; defX: root.sw - 360; defY: root.sh - 470
            Component.onCompleted: root.reg(wid, playerWin)
            Component.onDestruction: root.unreg(wid)
            PlayerWidget { anchors.fill: parent; pal: playerWin.pal; bg: playerWin.bgv; running: root.on("player") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("playpill")
        sourceComponent: WidgetWindow {
            host: root.host
            id: playpillWin
            wid: "playpill"; wc: root.wc("playpill"); widgetActive: root.on("playpill"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 430; ch: 150; defX: 440; defY: root.sh - 240
            Component.onCompleted: root.reg(wid, playpillWin)
            Component.onDestruction: root.unreg(wid)
            PlayPillWidget { anchors.fill: parent; pal: playpillWin.pal; bg: playpillWin.bgv; running: root.on("playpill") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("lyrics")
        sourceComponent: WidgetWindow {
            host: root.host
            id: lyricsWin
            wid: "lyrics"; wc: root.wc("lyrics"); widgetActive: root.on("lyrics"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 320; ch: 320; defX: 40; defY: root.sh - 420
            Component.onCompleted: root.reg(wid, lyricsWin)
            Component.onDestruction: root.unreg(wid)
            LyricsWidget { anchors.fill: parent; pal: lyricsWin.pal; bg: lyricsWin.bgv; running: root.on("lyrics") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("wpills")
        sourceComponent: WidgetWindow {
            host: root.host
            id: wpillsWin
            wid: "wpills"; wc: root.wc("wpills"); widgetActive: root.on("wpills"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 260; ch: 290; defX: 80; defY: 420
            Component.onCompleted: root.reg(wid, wpillsWin)
            Component.onDestruction: root.unreg(wid)
            WeatherPillsWidget { anchors.fill: parent; pal: wpillsWin.pal; bg: wpillsWin.bgv; running: root.on("wpills") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("progress")
        sourceComponent: WidgetWindow {
            host: root.host
            id: progressWin
            wid: "progress"; wc: root.wc("progress"); widgetActive: root.on("progress"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 300; ch: 214; defX: 1500; defY: 420
            Component.onCompleted: root.reg(wid, progressWin)
            Component.onDestruction: root.unreg(wid)
            ProgressWidget { anchors.fill: parent; pal: progressWin.pal; bg: progressWin.bgv; running: root.on("progress") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("storage")
        sourceComponent: WidgetWindow {
            host: root.host
            id: storageWin
            wid: "storage"; wc: root.wc("storage"); widgetActive: root.on("storage"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 330; ch: 76; defX: 660; defY: 440
            Component.onCompleted: root.reg(wid, storageWin)
            Component.onDestruction: root.unreg(wid)
            StorageWidget { anchors.fill: parent; pal: storageWin.pal; bg: storageWin.bgv; running: root.on("storage") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("trio")
        sourceComponent: WidgetWindow {
            host: root.host
            id: trioWin
            wid: "trio"; wc: root.wc("trio"); widgetActive: root.on("trio"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 330; ch: 104; defX: 660; defY: 530
            Component.onCompleted: root.reg(wid, trioWin)
            Component.onDestruction: root.unreg(wid)
            TrioWidget { st: root.stats; anchors.fill: parent; pal: trioWin.pal; bg: trioWin.bgv; running: root.on("trio") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("forecast")
        sourceComponent: WidgetWindow {
            host: root.host
            id: forecastWin
            wid: "forecast"; wc: root.wc("forecast"); widgetActive: root.on("forecast"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: 360; ch: 240; defX: root.sw - 400; defY: 90
            Component.onCompleted: root.reg(wid, forecastWin)
            Component.onDestruction: root.unreg(wid)
            ForecastWidget { anchors.fill: parent; pal: forecastWin.pal; bg: forecastWin.bgv; running: root.on("forecast") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("music")
        sourceComponent: WidgetWindow {
            host: root.host
            id: musicWin
            wid: "music"; wc: root.wc("music"); widgetActive: root.on("music"); editing: root.editing; hidden: root.hideWidgets
            // it grows when you open the lyrics
            bw: root.sw; bh: root.sh; cw: 420; ch: Math.ceil(musW.wantH); defX: 40; defY: root.sh - 520
            Component.onCompleted: root.reg(wid, musicWin)
            Component.onDestruction: root.unreg(wid)
            MusicCardWidget { id: musW; anchors.fill: parent; pal: musicWin.pal; bg: musicWin.bgv; running: root.on("music") && !root.hideWidgets }
        }
    }
    // made only while it is on (an off widget takes no memory)
    Loader {
        active: root.on("datepill")
        sourceComponent: WidgetWindow {
            host: root.host
            id: datepillWin
            wid: "datepill"; wc: root.wc("datepill"); widgetActive: root.on("datepill"); editing: root.editing; hidden: root.hideWidgets
            bw: root.sw; bh: root.sh; cw: Math.max(160, Math.ceil(dpW.wantW)); ch: 52; defX: 40; defY: 300
            Component.onCompleted: root.reg(wid, datepillWin)
            Component.onDestruction: root.unreg(wid)
            DatePillWidget { id: dpW; anchors.fill: parent; pal: datepillWin.pal; bg: datepillWin.bgv; running: root.on("datepill") && !root.hideWidgets }
        }
    }
    Loader { active: root.on("visualizer")
        sourceComponent: WidgetWindow {
            host: root.host
            id: vizWin
            wid: "visualizer"; wc: root.wc("visualizer"); widgetActive: root.on("visualizer"); editing: root.editing; hidden: root.hideWidgets
            free: true; passive: true
            bw: root.sw; bh: root.sh
            defW: root.sw; defH: 180; defX: 0; defY: root.sh - 180
            Component.onCompleted: root.reg(wid, vizWin)
            Component.onDestruction: root.unreg(wid)
            VizWidget { anchors.fill: parent; running: root.on("visualizer") && !root.hideWidgets && !Look.lite; style: vizWin.sty !== "" ? vizWin.sty : "bars"; flip: vizWin.flp; pal: vizWin.pal; colorMode: vizWin.vcolor !== "" ? vizWin.vcolor : "accent"
                nBars: Number(root.optOf("visualizer", "bars", 64)); shape: root.optOf("visualizer", "shape", "square"); spacing: root.optOf("visualizer", "gap", "normal")
                gain: Number(root.optOf("visualizer", "gain", "1.4")) }
        }
    }
    readonly property var deskRoot: root
    Loader {
        active: root.editing
        sourceComponent: EditorWindow { root: deskRoot }
    }
}
