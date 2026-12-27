import PonieShell.Backend 1.0
import QtQuick
import "DockLayout.js" as DockLayout

// The dock (Settings > Dock), rebuilt in V3.22. Two layer windows:
//   - the dock itself, which only exists while it is shown, at its full size (it never resizes while it moves);
//   - with "Show on hover", a thin invisible strip along the screen edge that brings it back.
// Bottom, left or right edge. Pinned apps from desktop.json, then every open app; the song that plays; apps button.
Item {
    id: dock
    objectName: "dock"
    required property var host
    Component.onCompleted: {
        LauncherBackend.startDock()
        ActiveWindowBackend.watchDock(true)
    }
    readonly property var entries: JSON.parse(LauncherBackend.apps)
    function lookup(id) { return entries.find(e => e.id === id || e.startupClass === id) || null }
    property var dc: ({})
    DockConfigEdits { id: edits; backend: ConfigBackend; saved: dock.dc }
    readonly property var config: edits.config
    // V4.89: how app icons look (Edit mode > Icons, desktop.json "icons") and the desktop shell (it opens Edit mode)
    property var ic: ({})
    property bool pinned: false
    property bool hovering: false
    readonly property bool on: config.enabled === true
    readonly property bool fullscreenActive: host.fullscreenActive
    onFullscreenActiveChanged: if (fullscreenActive) {
        hideTimer.stop()
        hovering = false
        overPanelItems = false
    }
    readonly property bool autoHide: config.hover !== false
    readonly property bool hoverOnly: autoHide && !pinned && !editing
    readonly property bool reveal: on && (!autoHide || pinned || hovering || apps.open || edit.open || editing || dragging !== null)
    // Settings > Dock > Keep room for it: while the dock stays out (no hover-to-reveal, or held open with its pin),
    // windows keep away from it, like they do from the bar (an open browser ends above it, not under it)
    readonly property bool reserve: on && config.reserve !== false && (!autoHide || pinned)
    readonly property string edge: config.position === "left" || config.position === "right" ? config.position : "bottom"
    readonly property bool vert: edge === "left" || edge === "right"
    readonly property real edgeInset: reserve ? AppBarBackend.dockInset : 0
    readonly property real alpha: Look.flat ? 1 : opacityValue
    // the app icons (AppIcon.qml): Edit mode > Icons, else Settings > Dock: in a neutral grey (Tint), in a shade of your
    // wallpaper (Match the wallpaper, the default) or as they come
    readonly property string look: {
        const l = ic && ic.look ? ic.look : "auto"
        if (l !== "auto") return l
        return config.tint === true ? "grey" : (config.shade !== false ? "tinted" : "original")
    }
    readonly property bool cropCircle: ic.crop === "circle"
    readonly property string style: ["pills", "full", "minimal", "groups"].includes(config.style) ? config.style : "floating"
    readonly property bool minimal: style === "minimal"
    readonly property bool grouped: style === "groups"
    property color barFill: Qt.rgba(0.08, 0.08, 0.11, 0.76)
    property color barLine: pal.line
    readonly property string opacityKey: grouped ? "groupOpacity" : (minimal ? "minimalOpacity" : "opacity")
    readonly property real opacityValue: {
        const setting = config[opacityKey]
        const value = setting === null || setting === undefined ? NaN : Number(setting)
        return Number.isFinite(value) ? value : (grouped ? barFill.a : (minimal ? 0.95 : 0.78))
    }
    // A painted lens replaces the Rectangle fill. Apply the per-style setting
    // to that same lens, keeping icons and the full-opacity accessibility mode independent.
    readonly property real glassAlpha: Look.golden && !Look.reduceGlass ? Look.glassOpacity * alpha : Look.glassOpacity
    readonly property bool backgroundOn: minimal ? config.minimalBackground === true : config.background !== false
    readonly property bool groupBackground: grouped && backgroundOn
    readonly property color groupFill: alpha === barFill.a ? barFill : Qt.rgba(barFill.r, barFill.g, barFill.b, alpha)
    readonly property int groupSpacing: 8
    readonly property int groupInset: 4
    readonly property bool separateApps: !minimal && !grouped && style !== "pills"
    // the shape every app sits on: Edit mode > Icons (V4.89), else the dock's own (V4.87)
    readonly property string shape: {
        const s = ic && ic.shape !== undefined ? ic.shape : "auto"
        if (s !== "auto") return s === "none" ? "" : s
        return config.iconShape || (style === "pills" ? "squircle" : "")
    }
    readonly property int icon: Math.max(24, Math.min(64, config.iconSize || 34))     // app icon size
    // V4.89: the shape takes the icon's own room (it made the dock bigger before; now the picture sits inside it)
    readonly property int tile: icon
    readonly property int gap: config.gap !== undefined ? Math.max(0, Math.min(24, config.gap)) : 6
    readonly property int cell: tile + 12   // room for one app along the dock
    readonly property int thick: tile + 26  // the dock's width across
    readonly property int groupThickness: thick - 8
    property bool editing: false

    // 0 = hidden, 1 = shown; the window stays until the slide is over
    property real t: reveal ? 1 : 0
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }

    property bool initDone: false
    // Settings > Dock > Pinned at startup: at the start, and at once when you switch it (V4.95; before, it waited for the
    // next start, so the switch looked like it did nothing)
    property bool lastPinStart: false
    onConfigChanged: {
        if (!initDone && config.enabled !== undefined) { pinned = config.pinnedStartup === true; lastPinStart = pinned; initDone = true; return }
        const ps = config.pinnedStartup === true
        if (initDone && ps !== lastPinStart) { lastPinStart = ps; pinned = ps }
    }
    // Wait one event-loop turn so moving between the panel and its icons is still a continuous hover.
    Timer {
        id: hideTimer
        interval: dock.hoverOnly && !apps.open ? 0 : 700
        onTriggered: if (!dockMouse.containsMouse && !dock.overPanelItems && !apps.overPanel) dock.hovering = false
    }
    // V5.01: the pointer on the dock's own card, its apps and modules included. A module or an icon with its own
    // hover took the hover from dockMouse (it lies under the card): the dock hid under the pointer and came back,
    // over and over, when you went from an empty spot of the dock onto an icon
    property bool overPanelItems: false
    Loader {
        id: apps
        active: false
        readonly property bool open: item?.open ?? false
        readonly property bool overPanel: item?.overPanel ?? false
        function toggle() { active = true; item.open = !item.open }
        source: "DockApps.qml"
        onLoaded: item.dock = dock
        function unload() { if (!item?.visible) { active = false; hideTimer.restart() } }
        Connections { target: apps.item; function onVisibleChanged() { Qt.callLater(apps.unload) } }
    }
    Loader {
        id: edit
        active: false
        readonly property bool open: item?.open ?? false
        function menuAt(app, x, y, win) { active = true; item.menuAt(app, x, y, win) }
        source: "DockEdit.qml"
        onLoaded: item.dock = dock
        function unload() { if (!item?.visible) { active = false; hideTimer.restart() } }
        Connections { target: edit.item; function onVisibleChanged() { Qt.callLater(edit.unload) } }
    }
    NPal { id: pal; theme: "shell"; alpha: dock.alpha; backgroundTone: dockGlass.backgroundTone }
    function buttonFill(active, hovered) {
        if (active && !minimal && !grouped) return pal.primary
        if (minimal) return hovered || active ? Qt.rgba(pal.cardHi.r, pal.cardHi.g, pal.cardHi.b, alpha) : "transparent"
        if (hovered) return pal.cardHi
        if (grouped) return "transparent"
        return pal.card
    }
    function setKey(key, value) { edits.setKey(key, value) }
    function preview(key, value) { edits.preview(key, value) }
    function setLayout(groups) { edits.setGroups(groups) }
    function setApps(items) { edits.setApps(items) }
    function setPin(id, on) { edits.setPin(id, on) }
    onEditingChanged: if (!editing) edits.previewValues = ({})

    // A pin uses the name it was saved under, even when its desktop file has another name.
    function idOf(item) { return item.pin ? item.key : DockLayout.appId(item) }
    function isPinned(item) { return (config.apps || []).includes(idOf(item)) }
    function pin(item, on) { setPin(idOf(item), on) }
    function move(item, delta) {
        const apps = (config.apps || []).slice()
        const from = apps.indexOf(idOf(item)), to = from + delta
        if (from < 0 || to < 0 || to >= apps.length) return
        apps.splice(to, 0, apps.splice(from, 1)[0])
        setApps(apps)
    }

    readonly property var player: Player.has ? Player : null
    readonly property var mods: Array.isArray(config.mods) ? config.mods : ["music"]
    readonly property var otherMods: mods.filter(function(m) { return m !== "music" && m !== "apps" && m !== "pin" && m !== "launcher" })
    readonly property bool showMedia: mods.indexOf("music") >= 0 && config.media !== false && player !== null
    readonly property var layout: DockLayout.parts(config)
    readonly property var order: DockLayout.order(config)
    property Item appsBlock: null


    // V4.92: magnify under the pointer, like the dock of macOS (Edit mode > Dock: 0 = off .. 100 = twice as big).
    // The apps near the pointer grow out of the dock, the closer the bigger, on a soft curve over about 2.5 apps.
    readonly property real mag: Math.max(0, Math.min(1, (config.magnify !== undefined ? Number(config.magnify) : 0) / 100))
    property real px: -100000              // the pointer along the dock, in the window
    property bool over: false               // the pointer is on the dock
    property real hovK: over && mag > 0 ? 1 : 0
    Behavior on hovK { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }
    readonly property real range: 2.6 * cell
    property var mf: []                     // how much each app grows (0 .. 1)
    readonly property real extraSum: { let s = 0; for (let i = 0; i < mf.length; i++) s += mf[i]; return s * cell * mag * hovK }
    function magnifyAt(p) {
        // HoverHandler also fires when magnification moves the panel under a still pointer.
        if (Look.golden && (dragging || (p === px && mf.length === items.length))) return
        px = p
        if (mag <= 0) return
        const n = items.length
        if (grouped) {
            const out = Array(n).fill(0)
            for (const pill of panel.pillItems) {
                for (const slot of pill.cells) {
                    if (slot.appIndex < 0 || !slot.item) continue
                    const center = slot.mapToItem(dockMouse, slot.width / 2, slot.height / 2)
                    const distance = Math.abs(p - (vert ? center.y : center.x))
                    out[slot.appIndex] = distance >= range ? 0 : (Math.cos(distance / range * Math.PI) + 1) / 2
                }
            }
            mf = out
            return
        }
        // where the apps start in the row (whatever is before them does not grow), and the line before them
        const lead = (appsBlock ? (vert ? appsBlock.y : appsBlock.x) : 0)
            + (layout.indexOf("apps") > 0 && separateApps ? 1 + gap : 0)
        // the dock grows to both sides: the pointer is taken back to where it would be on the dock at rest
        const lr = vert ? list.height : list.width
        const l0 = lr - extraSum
        const pl = p - (vert ? panelItem.y + list.y : panelItem.x + list.x)
        const pr = lr > 0 ? (pl - lr / 2) * (l0 / lr) + l0 / 2 : pl
        const out = []
        for (let i = 0; i < n; i++) {
            const c = lead + i * (cell + gap) + cell / 2
            const d = Math.abs(pr - c)
            out.push(d >= range ? 0 : (Math.cos(d / range * Math.PI) + 1) / 2)
        }
        mf = out
    }
    property Item panelItem: null

    function tid(t) { return t.icon }
    function clickApp(app) {
        if (app.tl) ActiveWindowBackend.dockAction(app.tl.hwnd, false)
        else if (app.entry) LauncherBackend.launch(app.entry.id)
    }
    readonly property var baseItems: DockLayout.apps((config.apps || []).filter(id => lookup(id)),
        entries, ActiveWindowBackend.windows, lookup)
    // Window focus changes can reorder the backend's list. A drag of an
    // unpinned app is local to this session and never changes desktop.json.
    property var runningOrder: []
    readonly property var items: {
        if (!Look.golden || grouped || !runningOrder.length) return baseItems
        const ranks = new Map(runningOrder.map((id, i) => [id, i]))
        const running = baseItems.filter(a => !a.pin)
        running.sort((a, b) => (ranks.get(idOf(a)) ?? ranks.size) - (ranks.get(idOf(b)) ?? ranks.size))
        return baseItems.filter(a => a.pin).concat(running)
    }
    readonly property var appMap: {
        const out = new Map()
        items.forEach((app, index) => out.set("app:" + DockLayout.appId(app), { app: app, index: index }))
        return out
    }
    readonly property var defaultPills: DockLayout.defaults(layout, items)
    readonly property string pillSignature: {
        const groups = DockLayout.visible(DockLayout.resolve(defaultPills, config.pillGroups), defaultPills)
        return JSON.stringify(groups.map(group => group.filter(key => key !== "mod:music" || showMedia))
            .filter(group => group.length))
    }
    readonly property var pillNames: JSON.parse(pillSignature)
    // Hit-test the fixed Loader slots, independent of the icons' drag transforms.
    property Item dragging: null
    property Item destination: null
    property real dragOffset: 0
    function cancelDrag() {
        dragging = null
        destination = null
    }
    function dragOver(source, pos) {
        const p = dockMouse.mapToItem(panel, pos.x, pos.y)
        if (!panel.contains(p)) return null
        const slots = grouped ? DockLayout.flatten(panel.pillItems.map(pill => pill.cells))
                              : appsBlock?.item?.children || []
        const margin = (grouped ? groupSpacing : gap) / 2
        for (const slot of slots) {
            if (!(slot.appIndex >= 0) || !slot.item || slot === source) continue
            if (!grouped && slot.appData.pin !== source.appData.pin) continue
            const local = slot.mapFromItem(panel, p.x, p.y)
            const posAlong = vert ? local.y : local.x
            if (posAlong >= -margin && posAlong < (vert ? slot.height : slot.width) + margin) return slot
        }
        return null
    }
    function dropApp(source, target) {
        if (!target || !source || source === target) return
        if (grouped) {
            const keys = DockLayout.flatten(pillNames)
            const from = keys.indexOf(source.key), to = keys.indexOf(target.key)
            if (from < 0 || to < 0) return
            const groups = DockLayout.resolve(defaultPills, config.pillGroups)
            const before = keys[to + (to > from ? 1 : 0)]
            setLayout(DockLayout.move(groups, source.key, before, target.key))
            return
        }
        const order = source.appData.pin ? config.apps : items.filter(a => !a.pin).map(idOf)
        const from = order.indexOf(idOf(source.appData)), to = order.indexOf(idOf(target.appData))
        if (from < 0 || to < 0 || from === to) return
        if (source.appData.pin) move(source.appData, to - from)
        else {
            order.splice(to, 0, order.splice(from, 1)[0])
            runningOrder = order
        }
    }
    component DockTile: Item {
        property color color: "transparent"
        anchors.fill: parent
        Rectangle { anchors.fill: parent; visible: dock.minimal || dock.grouped || dock.shape === ""
            radius: Look.sq ? 0 : (dock.grouped ? Math.min(width, height) / 2 : width * 0.36); color: parent.color
            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(140) } } }
        Blob { anchors.fill: parent; visible: !dock.minimal && !dock.grouped && dock.shape !== ""
            kind: dock.shape === "squircle" ? "square" : dock.shape; corner: 0.34; color: parent.color }
    }

    Component {
        id: appCellComponent
        Item {
            id: app
            readonly property var appData: parent ? parent.appData : ({ tl: null })
            readonly property int appIndex: parent ? parent.appIndex : 0
            // magnified: it takes more room along the dock and its icon grows out of the dock's far side
            readonly property real k0: dock.mag * dock.hovK * (appIndex >= 0 && appIndex < dock.mf.length ? dock.mf[appIndex] : 0)
            property real k: k0
            Behavior on k {
                enabled: Look.motionEnabled
                NumberAnimation {
                    duration: Look.motionDuration(110)
                    easing.type: Look.glassSprings ? Easing.BezierSpline : Easing.OutQuad
                    easing.bezierCurve: Look.smooth
                }
            }
            readonly property real len: dock.cell * (1 + k)
            width: dock.vert ? dock.thick - 12 : len
            height: dock.vert ? len : dock.thick - 12
            readonly property bool lifted: dock.dragging !== null && dock.dragging === parent
            z: lifted ? 3 : k > 0.01 ? 2 : 1
            // Preview the gap without mutating the model until the button is released.
            property real shift: {
                const a = dock.dragging, b = dock.destination
                if (lifted) return dock.dragOffset
                if (!a || !b || !parent || parent.parent !== a.parent || b.parent !== a.parent) return 0
                const first = a.index, last = b.index, i = parent.index
                const step = (dock.vert ? a.height : a.width) + a.parent.spacing
                return first < i && i <= last ? -step : last <= i && i < first ? step : 0
            }
            transform: Translate {
                x: dock.vert ? 0 : app.shift
                y: dock.vert ? app.shift : 0
            }
            Behavior on shift {
                enabled: Look.motionEnabled && dock.dragging !== null && !app.lifted
                NumberAnimation { duration: Look.motionDuration(110); easing.type: Easing.OutQuad }
            }
            readonly property bool running: appData.tl !== null
            readonly property bool act: !!appData.tl && appData.tl.activated
            Rectangle {
                anchors.centerIn: ico
                width: ico.size + 8; height: width
                radius: Look.sq ? 0 : 10
                visible: dock.minimal
                color: app.act ? pal.container : pal.card
                opacity: app.act || appM.containsMouse ? dock.alpha : 0
                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(120) } }
            }
            AppIcon {
                id: ico
                readonly property real s: dock.tile * (1 + app.k)
                x: dock.edge === "left" ? (app.width - dock.tile) / 2 + 2 : (dock.edge === "right" ? (app.width + dock.tile) / 2 - s - 2 : (app.width - s) / 2)
                y: dock.vert ? (app.height - s) / 2 : (app.height + dock.tile) / 2 - s - 2
                size: s
                name: appData.entry ? (appData.entry.icon || "") : (appData.tl ? dock.tid(appData.tl) : (appData.key || ""))
                keys: [appData.key, appData.entry ? appData.entry.id : "", appData.entry ? appData.entry.name : "", appData.tl ? dock.tid(appData.tl) : ""]
                look: dock.look
                cropCircle: dock.cropCircle
                shape: dock.minimal ? "" : dock.shape
                colors: pal
                hover: appM.containsMouse && dock.mag === 0
                pressed: appM.pressed
                active: app.act
            }
            // open: a dot, the focused one a longer line
            Rectangle {
                visible: app.running
                readonly property real thickness: dock.minimal ? 3 : 4
                readonly property real length: app.act ? (dock.minimal ? 10 : 14) : (dock.minimal ? 3 : 5)
                radius: Look.sq ? 0 : (2)
                color: app.act ? pal.primary : pal.fg
                opacity: app.act ? 1 : 0.5
                width: dock.vert ? thickness : length
                height: dock.vert ? length : thickness
                x: dock.edge === "left" ? 0 : (dock.edge === "right" ? parent.width - width : (parent.width - width) / 2)
                y: dock.vert ? (parent.height - height) / 2 : parent.height - height
                Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
                Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
            }
            MouseArea {
                id: appM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: app.lifted ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                preventStealing: Look.golden
                property point start
                property string armedId: ""
                property bool moved: false
                onPressed: function(m) {
                    moved = false
                    armedId = Look.golden && m.button === Qt.LeftButton ? dock.idOf(appData) : ""
                    if (armedId) start = mapToItem(dockMouse, m.x, m.y)
                }
                onPositionChanged: function(m) {
                    if (!armedId || !(pressedButtons & Qt.LeftButton)) return
                    const p = mapToItem(dockMouse, m.x, m.y)
                    if (!moved && Math.abs(p.x - start.x) + Math.abs(p.y - start.y) > 4) {
                        moved = true
                        dock.dragging = app.parent
                    }
                    if (!moved || !dock.dragging) return
                    dock.dragOffset = dock.vert ? p.y - start.y : p.x - start.x
                    dock.destination = dock.dragOver(app.parent, p)
                }
                onCanceled: { armedId = ""; dock.cancelDrag() }
                onReleased: function(m) {
                    const valid = moved && Look.golden && dockWin.visible && dock.dragging === app.parent
                        && armedId === dock.idOf(appData) && m.button === Qt.LeftButton
                    const target = valid ? dock.dragOver(app.parent, mapToItem(dockMouse, m.x, m.y)) : null
                    armedId = ""
                    dock.cancelDrag()
                    if (target) dock.dropApp(app.parent, target)
                }
                onClicked: function(m) {
                    if (moved) return
                    if (m.button === Qt.RightButton) { const p = mapToItem(null, m.x, m.y); edit.menuAt(appData, p.x, p.y, dockWin); return }
                    dock.clickApp(appData)
                }
            }
        }
    }

    // Both rice-dock surfaces use WlrLayer.Top. At logon Windows can leave
    // a hidden topmost tool behind normal windows. Restack after Qt shows it.
    function stackDock() {
        if (dockWin.visible && !apps.open && !edit.open) dockWin.raise()
        // The two windows overlap briefly at the end of the slide.
        if (strip.visible) strip.raise()
    }

    // ---------------- the strip that brings the dock back ----------------
    Window {
        transientParent: null
        flags: Qt.FramelessWindowHint | Qt.Tool | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        x: host.screenX + (dock.vert ? (dock.edge === "left" ? 0 : host.screenW - width) : (host.screenW - width) / 2)
        y: host.screenY + (dock.vert ? (host.screenH - height) / 2 : host.screenH - height)
        id: strip
        visible: !dock.fullscreenActive && dock.on && dock.autoHide && !dock.reveal && dock.t < 0.05
        color: "transparent"
        objectName: "dockStrip"
        onVisibleChanged: if (visible) Qt.callLater(arm)
        function arm() {
            if (!visible) return
            dock.stackDock()
            // Windows may deliver the last move to the closing dock and no
            // enter to the strip if the pointer is already resting on it.
            if (!visible || typeof ConfigBackend.cursorPosition !== "function") return
            const p = ConfigBackend.cursorPosition()
            if (p.x >= x && p.x < x + width && p.y >= y && p.y < y + height)
                enterEdge()
        }
        function enterEdge() {
            if (!visible) return
            hideTimer.stop()
            dock.hovering = true
        }
        width: dock.vert ? 3 : Math.max(200, panel.width)
        height: dock.vert ? Math.max(200, panel.height) : 3
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: strip.enterEdge()
            onPositionChanged: strip.enterEdge()
        }
    }

    // ---------------- the dock ----------------
    Window {
        transientParent: null
        flags: Qt.FramelessWindowHint | Qt.Tool | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        x: host.screenX + (dock.vert ? (dock.edge === "left" ? dock.edgeInset : host.screenW - width - dock.edgeInset) : (host.screenW - width) / 2)
        y: host.screenY + (dock.vert ? (host.screenH - height) / 2 : host.screenH - height - dock.edgeInset)
        id: dockWin
        visible: !dock.fullscreenActive && dock.on && (dock.reveal || dock.t > 0.01)
        color: "transparent"
        objectName: "dockWindow"
        onVisibleChanged: {
            if (visible) Qt.callLater(dock.stackDock)
            else dock.cancelDrag()
        }
        readonly property real depth: dock.reserve ? dock.thick + (dock.style === "full" ? 0 : 10) : 0
        function sync() { AppBarBackend.reserveWindow("dock", dockWin, dock.edge, depth) }
        Component.onCompleted: sync()
        onDepthChanged: Qt.callLater(sync)
        Connections { target: dock; function onEdgeChanged() { Qt.callLater(dockWin.sync) } }
        readonly property real popOut: dock.mag > 0 ? Math.ceil(dock.tile * dock.mag) + 8 : 0
        readonly property real grow: dock.mag > 0 ? Math.ceil(2.2 * dock.cell * dock.mag) : 0
        width: dock.style === "full" ? (dock.vert ? panel.width + popOut : host.screenW) : (dock.vert ? panel.width + 18 + popOut : panel.width - dock.extraSum + 24 + grow)
        height: dock.style === "full" ? (dock.vert ? host.screenH : panel.height + popOut) : (dock.vert ? panel.height - dock.extraSum + 24 + grow : panel.height + 18 + popOut)
        readonly property rect inputRect: {
            const area = dock.hoverOnly ? hoverSurface : panel
            return dock.hoverOnly || dock.mag > 0 ? Qt.rect(area.x, area.y, area.width, area.height) : Qt.rect(0, 0, 0, 0)
        }
        onInputRectChanged: Qt.callLater(syncMask)
        function syncMask() {
            const r = inputRect
            AppBarBackend.dockMask(dockWin, r.x, r.y, r.width, r.height)
        }
        Item {
            id: hoverSurface
            x: dock.edge === "left" ? 0 : panel.x
            y: panel.y
            width: dock.edge === "left" ? panel.x + panel.width
                : dock.edge === "right" ? parent.width - panel.x : panel.width
            height: dock.vert ? panel.height : parent.height - panel.y
        }
        MouseArea {
            id: dockMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            // while it slides away, a window that appears or moves under a still pointer says "entered" by itself:
            // only a real movement of the pointer brings the dock back then
            onEntered: { hideTimer.stop(); if (dock.reveal) dock.hovering = true }
            onPositionChanged: function(m) {
                hideTimer.stop(); dock.hovering = true
                const q = mapToItem(panel, m.x, m.y)
                dock.over = q.x >= 0 && q.y >= 0 && q.x <= panel.width && q.y <= panel.height
                dock.magnifyAt(dock.vert ? m.y : m.x)
            }
            onExited: { dock.over = dock.overPanelItems; if (dock.autoHide && !edit.open) hideTimer.restart() }
        }

        Rectangle {
            id: panel
            ShellGlass {
                id: dockGlass
                opacity: dock.glassAlpha
                on: Look.liquid && (!panel.bare || Look.golden)
                sampleInk: Look.golden && (dock.t === 1 || !dock.reveal)
                sourceOnly: panel.bare
                replaceBase: !panel.bare
                dark: !pal.light
                materialRole: "dock"
                textPanel: false
            }
            Frame { }      // V4.98 Minimal mode
            HoverHandler {
                id: panelHover
                onHoveredChanged: {
                    dock.overPanelItems = hovered
                    dock.over = hovered
                    if (hovered) { hideTimer.stop(); if (dock.reveal) dock.hovering = true }
                    else if (dock.autoHide && !edit.open && !dockMouse.containsMouse) hideTimer.restart()
                }
                // the magnifying follows the pointer over the icons and modules too
                onPointChanged: if (hovered && dock.mag > 0) { const q = panel.mapToItem(dockMouse, point.position.x, point.position.y); dock.magnifyAt(dock.vert ? q.y : q.x) }
            }
            Component.onCompleted: dock.panelItem = panel
            // sits 10 px from its edge; hidden = slid out over that edge
            readonly property real away: (dock.vert ? width : height) + 14
            readonly property bool full: dock.style === "full"
            readonly property real m: full ? 0 : 10
            x: dock.vert ? (dock.edge === "left" ? m : parent.width - width - m) : (full ? 0 : (parent.width - width) / 2)
            y: dock.vert ? (full ? 0 : (parent.height - height) / 2) : parent.height - height - m
            transform: Translate {
                x: dock.edge === "left" ? -panel.away * (1 - dock.t) : (dock.edge === "right" ? panel.away * (1 - dock.t) : 0)
                y: dock.edge === "bottom" ? panel.away * (1 - dock.t) : 0
            }
            opacity: 0.4 + 0.6 * dock.t
            width: dock.vert ? dock.thick : (full ? parent.width : list.implicitWidth + 20)
            height: dock.vert ? (full ? parent.height : list.implicitHeight + 20) : dock.thick
            radius: Look.sq ? 0 : (full ? 0 : Math.min(dock.thick / 2, 26))
            readonly property bool bare: !dock.backgroundOn || dock.style === "pills" || dock.grouped
            readonly property var pillItems: list.children.filter(part => part.dockPill && part.visible && part.width > 0 && part.height > 0)
            color: bare ? "transparent" : pal.surface
            border.width: bare || full || Look.golden ? 0 : 1
            border.color: pal.line
            Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(240) } }
            // a right click on the dock: its menu (Edit dock, Add apps)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: function(m) { const p = mapToItem(null, m.x, m.y); edit.menuAt(null, p.x, p.y, dockWin) }
            }

            // V4.94: the dock is a row in the order you set (Edit mode > Dock > Modules): the pin, your apps, the song,
            // the modules and the all-apps button. Existing parts slide to make room for a part that appears.
            Transition { id: slideT; enabled: Look.motionEnabled; NumberAnimation { properties: "x,y"; duration: Look.motionDuration(420); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.05 } }
            Grid {
                id: list
                // A hidden Qt window doesn't polish its grids. Resolve the
                // panel size for the edge strip before the first reveal.
                onChildrenChanged: if (!dockWin.visible) Qt.callLater(forceLayout)
                anchors.centerIn: parent
                spacing: dock.grouped ? dock.groupSpacing : dock.gap
                columns: dock.vert ? 1 : 1000
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter
                // (not while the apps grow under the pointer: the row would lag behind it)
                move: dock.grouped || dock.hovK > 0.001 ? null : slideT
                // A Grid add transition can leave dock modules at its starting opacity after a shell reload.
                Repeater {
                    model: dock.grouped ? [] : dock.layout
                    delegate: Loader {
                        id: part
                        required property string modelData
                        required property int index
                        Component.onCompleted: if (modelData === "apps") dock.appsBlock = part
                        Component.onDestruction: if (dock.appsBlock === part) dock.appsBlock = null
                        sourceComponent: modelData === "pin" ? pinC : (modelData === "apps" ? appsC : (modelData === "music" ? musicC
                                         : (modelData === "launcher" ? launcherC : modC)))
                        // a module that has nothing to show (the song while nothing plays) takes no room
                        active: modelData !== "music" || dock.showMedia
                        visible: active
                        property string kind: modelData
                    }
                }
                Repeater {
                    model: dock.grouped ? dock.pillNames.length : 0
                    delegate: Rectangle {
                        id: pill
                        required property int index
                        readonly property bool dockPill: true
                        z: dock.dragging && dock.dragging.parent === pillRow ? 1 : 0
                        readonly property var names: dock.pillNames[index] || []
                        readonly property int inset: names.length === 1 && names[0].startsWith("mod:")
                            ? (names[0] === "mod:music" ? dock.groupSpacing : 0) : dock.groupInset
                        readonly property var cells: pillRow.children.filter(item => item.dockCell)
                        visible: pillRow.implicitWidth > 0 && pillRow.implicitHeight > 0
                        width: visible ? Math.max(dock.groupThickness, pillRow.implicitWidth + (dock.vert ? 0 : 2 * inset)) : 0
                        height: visible ? Math.max(dock.groupThickness, pillRow.implicitHeight + (dock.vert ? 2 * inset : 0)) : 0
                        radius: Look.sq ? 0 : Math.min(width, height) / 2
                        color: dock.groupBackground ? dock.groupFill : "transparent"
                        border.width: dock.groupBackground && (!Look.golden || dock.glassAlpha > 0) ? 1 : 0
                        border.color: dock.barLine
                        ShellGlass {
                            on: Look.liquid && dock.groupBackground
                            opacity: dock.glassAlpha
                            materialRole: "dock"; dark: !pal.light; textPanel: false
                        }
                        Frame { visible: dock.groupBackground && Look.sq && Look.frameIn > 0 }
                        Grid {
                            id: pillRow
                            onChildrenChanged: if (!dockWin.visible) Qt.callLater(forceLayout)
                            onPositioningComplete: if (!dockWin.visible) Qt.callLater(list.forceLayout)
                            anchors.centerIn: parent
                            columns: dock.vert ? 1 : Math.max(1, pill.names.length)
                            spacing: dock.gap
                            horizontalItemAlignment: Grid.AlignHCenter
                            verticalItemAlignment: Grid.AlignVCenter
                            Repeater {
                                model: pill.names.length
                                delegate: Loader {
                                    required property int index
                                    readonly property bool dockCell: true
                                    readonly property string key: pill.names[index] || ""
                                    readonly property string kind: key.startsWith("mod:") ? key.slice(4) : ""
                                    readonly property var dataForApp: dock.appMap.get(key)
                                    readonly property var appData: dataForApp ? dataForApp.app : ({ tl: null })
                                    readonly property int appIndex: dataForApp ? dataForApp.index : -1
                                    sourceComponent: dataForApp ? appCellComponent : kind === "pin" ? pinC
                                        : kind === "launcher" ? launcherC : kind === "music" ? musicC : kind ? modC : null
                                    z: item ? item.z : 1
                                }
                            }
                        }
                    }
                }
            }

            // ---- the parts
            Component { id: modC
                DockMod { kind: parent ? parent.kind : ""; host: dock; np: pal }
            }
            Component { id: pinC
                Item {
                    width: dock.grouped ? dock.groupThickness : dock.tile
                    height: width
                    DockTile { color: dock.buttonFill(dock.pinned, pinM.containsMouse) }
                    MIcon { anchors.centerIn: parent; name: "keep"; glyph: String.fromCodePoint(0xF0403); size: 18
                        color: dock.pinned ? (dock.minimal || dock.grouped ? pal.primary : pal.inkPrimary) : pal.fg
                        rotation: dock.pinned ? 0 : 45
                        Behavior on rotation { RotationAnimation { duration: 200 } } }
                    MouseArea { id: pinM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dock.pinned = !dock.pinned }
                }

            }
            Component { id: launcherC
                Item {
                    width: dock.grouped ? dock.groupThickness : dock.tile
                    height: width
                    DockTile { color: dock.buttonFill(false, appsM.containsMouse) }
                    MIcon { anchors.centerIn: parent; name: "apps"; glyph: String.fromCodePoint(0xF003B); size: 18; color: pal.fg }
                    MouseArea { id: appsM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        // the dock's own app menu (Settings > Dock > App menu), else the launcher
                        onClicked: { if (dock.config.appMenu !== false) apps.toggle(); else dock.host.panel("launcher") } }
                }
            }
            Component { id: musicC
                Rectangle {
                    readonly property bool pill: dock.style === "pills"
                    width: mediaG.width + (pill ? 20 : 0)
                    height: mediaG.height + (pill ? 16 : 0)
                    radius: Look.sq ? 0 : (Math.min(width, height) / 2)
                    readonly property bool fillPill: pill && (!Look.golden || dock.backgroundOn)
                    ShellGlass {
                        on: Look.liquid && parent.fillPill && !dock.grouped
                        opacity: dock.glassAlpha
                        materialRole: "dock"; dark: !pal.light; textPanel: false
                    }
                    color: fillPill ? pal.surface : "transparent"
                    border.width: fillPill && !dock.grouped && (!Look.golden || dock.glassAlpha > 0) ? 1 : 0; border.color: pal.line
                Grid {
                    id: mediaG
                    onChildrenChanged: if (!dockWin.visible) Qt.callLater(forceLayout)
                    anchors.centerIn: parent
                    spacing: 8
                    columns: dock.vert ? 1 : 3
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter
                    RoundImage {
                        width: dock.grouped ? Math.min(38, dock.groupThickness - 2 * dock.groupSpacing) : 38
                        height: width
                        cornerRadius: 12
                        fallback: "♪"
                        source: dock.player && dock.player.art ? dock.player.art : ""
                    }
                    Column {
                        visible: dock.config.nowText !== false && !dock.vert
                        width: 130
                        T { width: parent.width; elide: Text.ElideRight; font.pixelSize: 12; font.bold: true; text: dock.player ? (dock.player.title || "") : "" }
                        T { width: parent.width; elide: Text.ElideRight; font.pixelSize: 10; color: pal.dim; text: dock.player ? (dock.player.artist || "") : "" }
                    }
                    Rectangle {
                        width: 34; height: 34; radius: Look.sq ? 0 : (17)
                        color: playM.containsMouse ? pal.cardHi : pal.card
                        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(140) } }
                        MIcon { anchors.centerIn: parent; size: 16
                            name: dock.player && dock.player.playing ? "pause" : "play_arrow"
                            glyph: String.fromCodePoint(dock.player && dock.player.playing ? 0xF03E4 : 0xF040A) }
                        MouseArea { id: playM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (dock.player) dock.player.toggle() }
                    }
                }
                }

            }
            Component { id: appsC
                Grid {
                    id: appsRow
                    onChildrenChanged: if (!dockWin.visible) Qt.callLater(forceLayout)
                    onPositioningComplete: if (!dockWin.visible) Qt.callLater(list.forceLayout)
                    spacing: dock.grouped ? dock.groupSpacing : dock.gap
                    columns: dock.vert ? 1 : 1000
                    horizontalItemAlignment: Grid.AlignHCenter
                    verticalItemAlignment: Grid.AlignVCenter
                    readonly property int at: dock.layout.indexOf("apps")

                    Rectangle { visible: dock.separateApps && appsRow.at > 0
                        width: dock.vert ? 30 : 1; height: dock.vert ? 1 : 30; color: pal.track }
                    Repeater {
                        model: dock.items.length
                        delegate: Loader {
                            required property int index
                            readonly property var appData: dock.items[index] || ({ tl: null })
                            readonly property int appIndex: index
                            sourceComponent: appCellComponent
                            z: item ? item.z : 1
                        }
                    }
                    Rectangle { visible: dock.separateApps && appsRow.at >= 0 && appsRow.at < dock.layout.length - 1
                        width: dock.vert ? 30 : 1; height: dock.vert ? 1 : 30; color: pal.track }
                }
            }
        }

        // a soft click on the dock's buttons (Settings > Sfx & sounds)
        SfxTap {}
    }
}
