import QtQuick
import QtQuick.Effects
import PonieShell.Backend 1.0

// PonieShadowShell f311fd2: bin/rice-niri and NiriBackdrop.qml.
// niri 8ed0da4: src/layout/{mod,monitor}.rs and src/animation/spring.rs.
Window {
    id: view
    title: "PonieShell Overview"
    transientParent: null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    // Use the same DirectComposition surface throughout. Changing native window
    // opacity mid-zoom can force Windows to switch presentation modes.
    color: "transparent"
    signal finished()
    signal syncPreviews()
    signal restackRequested()
    onActiveChanged: if (active) restackRequested()
    property var dataSet: ({ spaces: [] })
    readonly property var cfg: ConfigBackend.overviewConfig
    readonly property real dpr: Screen.devicePixelRatio
    property bool opened: false
    // Keep the real desktop visible until Qt has presented the wallpaper and
    // the unscaled DWM previews. Startup time must not advance the spring.
    property bool preparing: true
    property bool wallpaperReady: false
    property bool readyFrame: false
    property bool closingFrame: false
    property real progress: 0
    property real position: 0
    property int selected: 0
    property int targetWindow: 0
    // TaskView.qml and bin/rice-taskview (ordkey without focus_timestamp).
    NPal { id: pal; backgroundTone: surfaceGlass.backgroundTone; theme: "shell"; alpha: 0.86 }
    readonly property string query: searchInput.text
    readonly property var wins: {
        const all = []
        for (const space of dataSet.spaces) for (const w of space) all.push(w)
        return all.sort((a, b) => Number(b.ws === dataSet.active && b.focused)
                       - Number(a.ws === dataSet.active && a.focused) || a.hwnd - b.hwnd)
    }
    function hit(w) { return query === "" || (w.title + " " + w.cls).toLowerCase().indexOf(query.toLowerCase()) >= 0 }
    readonly property var found: query === "" ? [] : wins.filter(hit)
    function closeWindow(hwnd) {
        if (!opened || recovering || movingTile) return
        WmBackend.closePreview(hwnd)
        reload.interval = 180
        reload.restart()
    }
    // TaskView.qml: wsAt and moveNow. The niri strip uses monitor pixels
    // instead of the Task view's normalized workspace coordinates.
    function wsAt(x, y) {
        if (x < left || x > left + wsWidth) return -1
        for (let i = 0; i < dataSet.spaces.length; ++i) {
            const start = top + i * step
            if (y >= start && y <= start + wsHeight) return i
        }
        return -1
    }
    property bool movingTile: false
    property bool recovering: false
    function refreshRejectedAction() {
        // The visible list may have compacted while a thumbnail was held.
        // Keep Overview open and wait for fresh IDs before accepting a retry.
        recovering = true
        targetWindow = 0
        targets = ({})
        opened = true
        reload.interval = 0
        reload.restart()
    }
    function moveNow(w, to, original = dataSet) {
        if (movingTile || recovering || !opened || original !== dataSet ||
                to < 0 || to >= dataSet.slots.length || w.ws === to) return
        if (!WmBackend.movePreview(dataSet.slots[w.ws], dataSet.slots[to], w.hwnd)) {
            refreshRejectedAction()
            return
        }
        reload.stop()
        movingTile = true
        const nd = JSON.parse(JSON.stringify(dataSet))
        const there = nd.spaces[to]
        nd.spaces[w.ws] = nd.spaces[w.ws].filter(x => x.hwnd !== w.hwnd)
        const tile = Object.assign({}, w, {ws: to})
        there.push(tile)
        if (!tile.floating) {
            for (let j = 0; j < there.length; j++) {
                const x = there[j]
                x.x = nd.width * (there.length === 1 ? 0.01 : j / there.length + 0.005)
                x.w = nd.width * (there.length === 1 ? 0.98 : 1 / there.length - 0.01)
                x.y = nd.height * 0.02
                x.h = nd.height * 0.96
            }
        }
        dataSet = nd
        syncPreviews()
    }
    Timer {
        id: reload
        interval: 180
        onTriggered: {
            if (!view.opened) return
            if (typeof WmBackend.requestOverview === "function") { WmBackend.requestOverview(true); return }
            view.reloadData()
        }
    }
    function reloadData() {
            const next = Wm.projectOverview(WmBackend.beginOverview(view))
            const rejected = recovering
            recovering = false
            if (!next.spaces?.length) {
                if (rejected) {
                    opened = false
                    selected = dataSet.active
                    closeToTarget()
                }
                return
            }
            const previous = dataSet.slots[selected]
            const id = dataSet.workspaceIds?.[previous]
            const row = next.slots.indexOf(id ? next.workspaceIds?.indexOf(id) : previous)
            view.dataSet = next
            if (rejected || row !== view.selected) {
                view.switching = null
                view.position = view.selected = row < 0 ? next.active : row
            }
            if (rejected) view.advance(WmBackend.overviewTimeMs())
            else view.syncPreviews()
    }
    readonly property int previewTimeout: 1200 // Komorebi IPC timeout
    property double focusDeadline: 0
    property var opening: null
    property var switching: null
    property bool selecting: false
    property var targets: ({})
    property var panning: null
    property real pan: 0
    readonly property real overviewZoom: 0.5  // bin/rice-niri: overview.zoom
    // Qt applies the screen DPR to image provider requests. One cache key
    // and size for all workspaces and the blurred NiriBackdrop layer.
    readonly property int wallpaperWidth: Math.ceil(width * overviewZoom)
    readonly property real zoom: zoomAt(progress)
    function zoomAt(p) { return Math.max(0.0001, 1 - p * (1 - overviewZoom)) }
    readonly property real wsWidth: Math.ceil(width * zoom * dpr) / dpr
    readonly property real wsHeight: Math.ceil(height * zoom * dpr) / dpr
    readonly property real step: pitch(zoom)
    readonly property real left: roundPx((width - wsWidth) / 2)
    readonly property real top: roundPx((height - wsHeight) / 2) + roundPx(-position * step)
    function roundPx(v) { return Math.sign(v) * Math.round(Math.abs(v) * dpr) / dpr }
    function pitch(z) {
        return (Math.ceil(height * z * dpr) + Math.max(1, Math.round(height * 0.1 * z * dpr))) / dpr
    }
    function present(host) {
        x = host.screenX; y = host.screenY; width = host.screenW; height = host.screenH
        if (typeof WmBackend.requestOverview === "function") { WmBackend.requestOverview(false); return }
        presentData()
    }
    // Rust fetches the same State reply on the IPC worker. The Python
    // fallback above retains its synchronous beginOverview contract.
    Connections {
        target: WmBackend
        ignoreUnknownSignals: true
        function onOverviewReady(refresh) {
            if (!refresh) view.presentData()
            else if (view.opened && !view.movingTile) view.reloadData()
        }
    }
    function presentData() {
        closeGuard.stop()
        selecting = false
        const next = Wm.projectOverview(WmBackend.beginOverview(view))
        if (!next.spaces?.length) { Qt.callLater(finished); return }
        preparing = true
        recovering = movingTile = false
        searchInput.clear()
        readyFrame = false
        closingFrame = false
        if (next.wallpaper !== dataSet.wallpaper) wallpaperReady = false
        targets = ({})
        pan = progress = 0
        targetWindow = 0
        wheel.accumulated = wheel.lastTick = 0
        position = selected = next.active
        dataSet = next
        opened = true
        syncPreviews()
        show()
        requestActivate()
        // Create the native overlay swap chains before the first zoom sample.
        if (!positionHelpers) searchWindow.preflight = true
        searchInput.forceActiveFocus()
    }
    onAfterAnimating: {
        // Sample the spring and place DWM thumbnails on the same submitted frame.
        if (clock.running && !preparing && !closingFrame) advance(WmBackend.overviewTimeMs())
        if (closingFrame || (preparing && (!dataSet.wallpaper || (wallpaperReady && backdrop.status !== Image.Loading))))
            readyFrame = true
    }
    onFrameSwapped: {
        if (!readyFrame) return
        if (closingFrame) {
            Qt.callLater(view.finishClose)
            return
        }
        if (!preparing || !opened) return
        preparing = false
        const now = WmBackend.overviewTimeMs()
        opening = spring(progress, 1, cfg.ov, now)
        advance(now)
    }
    // All rice-niri profiles are critical or underdamped, with zero initial velocity.
    function spring(from, to, spec, now) {
        const w = Math.sqrt(spec[1]), beta = spec[0] * w
        const duration = Look.motionEnabled && from !== to ? -Math.log(0.0001) / beta : 0
        return { from, to, now, beta, duration, omega: Math.sqrt(Math.max(0, w*w - beta*beta)),
                 slowdown: Look.panelMotion.slowdown }
    }
    function value(a, now) {
        const t = (now - a.now) / (1000 * a.slowdown)
        if (t >= a.duration) { a.done = true; return a.to }
        const f = a.omega === 0 ? 1 + a.beta * t
            : Math.cos(a.omega * t) + a.beta / a.omega * Math.sin(a.omega * t)
        return a.to + Math.exp(-a.beta * t) * (a.from - a.to) * f
    }
    function toggle(index = selected, hwnd = 0) {
        if (selecting || recovering || movingTile || !opened) return
        preparing = opened = false
        reload.stop()
        targetWindow = hwnd
        selected = index
        // niri MoveGrab::on_ungrab activates the window in the same action
        // as closing Overview. Only this surface animates the transition.
        const slot = dataSet.slots[index]
        if (dataSet.workspaceIds?.length || hwnd || WmBackend.focusedId !== slot + 1) {
            clock.running = false
            selecting = true
            closeGuard.arm(previewTimeout)
            WmBackend.selectPreview(slot, hwnd)
        } else closeToTarget()
    }
    Connections {
        target: WmBackend
        function onPreviewMoved(ok) {
            view.movingTile = false
            if (!view.opened) return
            if (!ok) {
                view.refreshRejectedAction()
                return
            }
            reload.interval = 450
            reload.restart()
        }
        function onPreviewSelected(positions) {
            view.completeSelection(positions)
        }
    }
    function completeSelection(positions) {
        if (!selecting) return
        closeGuard.stop()
        selecting = false
        if (positions.stale) {
            refreshRejectedAction()
            return
        }
        if (positions.unavailable) {
            targetWindow = 0
            selected = dataSet.active
        }
        targets = positions
        closeToTarget()
    }
    function closeToTarget() {
        const now = WmBackend.overviewTimeMs()
        focusDeadline = now + previewTimeout
        switching = position !== selected ? spring(position, selected, cfg.ov, now) : null
        opening = spring(progress, 0, cfg.ov, now)
        if (dataSet.spaces[selected].some(tile => (targets[tile.hwnd] ?? tile.x) !== tile.x))
            panning = spring(0, 1, cfg.view, now)
        advance(now)
    }
    function scroll(direction) {
        const next = Math.max(0, Math.min(dataSet.spaces.length - 1, selected + direction))
        if (!opened || next === selected) return
        selected = next
        const now = WmBackend.overviewTimeMs()
        switching = spring(position, selected, cfg.ws, now)
        advance(now)
    }
    // Each spring sample can change several dependencies of the same x/y.
    // On Windows, publish only the final positions, before DWM sync, and
    // leave the hidden auxiliary HWNDs in place throughout the closing zoom.
    property bool updatingGeometry: false
    readonly property bool positionHelpers: typeof WmBackend.requestOverview !== "function"
                                            || (opened && !updatingGeometry)
    function advance(now) {
        updatingGeometry = true
        if (opening) progress = value(opening, now)
        if (switching) {
            let idx = value(switching, now)
            // workspace_render_idx: correct the apparent travel during a simultaneous zoom.
            if (opening && opening.now === switching.now && !switching.done) {
                const startStep = pitch(zoomAt(opening.from))
                idx = (idx * startStep - selected * (startStep - step)) / step
            }
            position = idx
            if (switching.done) switching = null
        }
        if (panning) {
            pan = value(panning, now)
            if (panning.done) panning = null
        }
        if (opening?.done) opening = null
        updatingGeometry = false
        syncPreviews()
        // Komorebi can still be animating a switch when shell motion is off.
        const moving = opening !== null || switching !== null || panning !== null
        const waiting = !moving && !opened && targetWindow !== 0 && now < focusDeadline &&
            (WmBackend.focusedId !== dataSet.slots[selected] + 1 || !WmBackend.focusPreview(targetWindow))
        clock.running = moving || waiting
        if (opened) return
        // Cover gaps before the last frame too. Normal samples postpone the
        // guard, so it never drives the zoom alongside afterAnimating.
        closeGuard.arm(100) // Three frames at the lowest Windows cap (30 Hz).
        if (clock.running) return
        // The last spring sample restores the exact physical desktop rects.
        // A swap from the previous frame can still be queued on the GUI thread.
        // Arm the close only after Qt processes the final geometry.
        readyFrame = false
        closingFrame = true
        update()
    }
    Timer {
        id: closeGuard
        function arm(ms) {
            interval = ms
            restart()
        }
        onTriggered: {
            if (view.opened || !view.visible) return
            // A lost reply may already have changed focus. Never resend it.
            if (view.selecting) view.completeSelection({unavailable: true})
            else if (view.closingFrame) view.finishClose()
            else view.advance(WmBackend.overviewTimeMs())
        }
    }
    function finishClose() {
        if (!closingFrame) return
        closeGuard.stop()
        closingFrame = false
        hide()
        WmBackend.releaseOverview()
        dataSet = { spaces: dataSet.spaces.map(() => []), wallpaper: dataSet.wallpaper }
        Qt.callLater(finished)
    }
    // Request a frame only while a transition or focus handoff is active.
    FrameAnimation {
        id: clock
        onTriggered: view.update()
    }
    onClosing: function(event) {
        if (!visible) return
        event.accepted = false
        if (opened) toggle()
    }
    Component.onDestruction: WmBackend.releaseOverview()

    Rectangle {
        anchors.fill: parent
        color: Look.macMode ? Look.macSurface : "#101114"
        visible: view.wallpaperReady || !view.dataSet.wallpaper || backdrop.status === Image.Error
    }
    Image {
        id: backdrop
        anchors.fill: parent
        visible: false
        source: view.dataSet.wallpaper || ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize.width: view.wallpaperWidth
    }
    MultiEffect {
        anchors.fill: parent
        source: backdrop
        visible: view.wallpaperReady && backdrop.status === Image.Ready
        blurEnabled: !Look.flat
        blur: 1
        blurMax: 48
        saturation: 0.15
        brightness: Look.macMode && Look.macLight ? 0 : -0.12
    }
    Item {
        id: input
        anchors.fill: parent
        focus: true
        TextInput { id: searchInput; width: 0; height: 0; opacity: 0; focus: true }
        // On an empty Komorebi workspace, Windows can raise this HWND on
        // mouse down without a Qt focus change. Observe the press passively.
        TapHandler {
            acceptedButtons: Qt.AllButtons
            gesturePolicy: TapHandler.DragThreshold
            onPressedChanged: if (pressed) view.restackRequested()
        }
        Keys.onPressed: function(event) {
            if (!view.opened) return
            if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                // The Windows hotkey forwards the arrow while Win is still held.
                if (event.modifiers !== Qt.NoModifier && event.modifiers !== Qt.MetaModifier) return
                view.scroll(event.key === Qt.Key_Down ? 1 : -1)
            } else if (event.modifiers !== Qt.NoModifier) return
            else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (!event.isAutoRepeat) {
                    if (event.key !== Qt.Key_Escape && view.found.length)
                        view.toggle(view.found[0].ws, view.found[0].hwnd)
                    else view.toggle()
                }
            } else return
            event.accepted = true
        }
        MouseArea {
            id: wheel
            anchors.fill: parent
            property real accumulated: 0
            property double lastTick: 0
            onWheel: function(event) {
                if (event.modifiers !== Qt.NoModifier) return
                accumulated += Look.notches(event)
                if (Math.abs(accumulated) < 1) return
                const now = WmBackend.overviewTimeMs()
                if (now - lastTick >= 50) {
                    view.scroll(accumulated < 0 ? 1 : -1)
                    lastTick = now
                }
                accumulated = 0
            }
        }
        Repeater {
            // Keep the shared wallpaper textures between uses, even though
            // the app list and native thumbnails are refreshed on each entry.
            model: view.dataSet.spaces.length
            delegate: Item {
                id: ws
                required property int index
                x: view.left
                y: view.top + index * view.step
                width: view.wsWidth
                height: view.wsHeight
                visible: y < view.height && y + height > 0
                RectangularShadow {
                    anchors.fill: parent
                    visible: Look.shadows
                    // Prepare the shadow shader behind the opaque first workspace.
                    opacity: view.preparing && view.wallpaperReady ? 1 : Math.min(1, Math.max(0, view.progress))
                    blur: 40 * view.zoom
                    spread: 10 * view.zoom
                    offset: Qt.vector2d(0, 10 * view.zoom)
                    color: "#50000000"
                }
                Image {
                    anchors.fill: parent
                    source: view.dataSet.wallpaper || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: view.wallpaperWidth
                    onStatusChanged: if (status === Image.Ready || status === Image.Error)
                        view.wallpaperReady = true
                }
                MouseArea { anchors.fill: parent; onClicked: if (view.opened) view.toggle(ws.index) }
                Repeater {
                    model: view.dataSet.spaces[ws.index]
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property bool lit: view.opened && view.query !== "" && view.hit(modelData)
                        opacity: view.opened && !view.hit(modelData) ? 0.3 : 1
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.golden ? Look.motionDuration(160) : 160 } }
                        onOpacityChanged: if (wasVisible) sync()
                        readonly property real shift: (view.targets[modelData.hwnd] ?? modelData.x) - modelData.x
                        x: view.roundPx((modelData.x + shift * view.pan) * view.zoom / view.dpr) + offset.x
                        y: view.roundPx(modelData.y * view.zoom / view.dpr) + offset.y
                        Item { id: offset; parent: ws }
                        onXChanged: if (pointer.drag.active || offset.x !== 0) sync()
                        onYChanged: if (pointer.drag.active || offset.y !== 0) sync()
                        z: pointer.drag.active ? 50 : 0
                        width: view.roundPx(modelData.w * view.zoom / view.dpr)
                        height: view.roundPx(modelData.h * view.zoom / view.dpr)
                        readonly property real borderSize: view.zoom * (Look.sq
                            ? (Look.frame === "thin" ? 1 : Math.max(1, Math.min(8, Look.minCfg.width ?? 3))) : view.cfg.border)
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -tile.borderSize
                            color: "transparent"
                            border.width: tile.borderSize
                            border.pixelAligned: false
                            border.color: tile.lit ? pal.primary : ws.index === view.selected && (view.targetWindow
                                ? tile.modelData.hwnd === view.targetWindow : tile.modelData.focused) ? view.cfg.active
                                  : Look.sq ? "#2e2e2e" : view.cfg.inactive
                        }
                        // Submit the final geometry once per animation frame, before Qt renders.
                        property bool wasVisible: false
                        function sync() {
                            if (!ws.visible && !wasVisible) return
                            wasVisible = ws.visible
                            const scale = view.dpr
                            WmBackend.placePreview(modelData.hwnd, Math.round((ws.x + x) * scale),
                                Math.round((ws.y + y) * scale), Math.round(width * scale),
                                Math.round(height * scale), ws.visible, opacity)
                        }
                        Connections {
                            target: view
                            function onSyncPreviews() { tile.sync() }
                        }
                        MouseArea {
                            id: pointer
                            anchors.fill: parent
                            drag.target: offset
                            drag.threshold: 8
                            onCanceled: { offset.x = 0; offset.y = 0 }
                            onReleased: function(m) {
                                if (offset.x !== 0 || offset.y !== 0) {
                                    const to = view.wsAt(tile.screenX + tile.width / 2, tile.screenY + tile.height / 2)
                                    offset.x = 0; offset.y = 0
                                    tile.sync()
                                    Qt.callLater(view.moveNow, tile.modelData, to, view.dataSet)
                                }
                            }
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onEntered: view.hoverTile = tile
                            onExited: if (view.hoverTile === tile) view.hoverTile = null
                            onClicked: function(m) {
                                if (m.button === Qt.MiddleButton || closeHit.containsMouse)
                                    view.closeWindow(tile.modelData.hwnd)
                                else if (view.opened) view.toggle(ws.index, tile.modelData.hwnd)
                            }
                            MouseArea {
                                id: closeHit
                                enabled: tile.width > 50
                                width: 22; height: 22; x: tile.width - 26; y: 4
                                hoverEnabled: true
                                onClicked: view.closeWindow(tile.modelData.hwnd)
                            }
                        }
                        readonly property bool closeHovered: closeHit.containsMouse
                        readonly property bool dragging: pointer.drag.active
                        readonly property real screenX: ws.x + x
                        readonly property real screenY: ws.y + y
                    }
                }
            }
        }
    }
    // DWM composes thumbnails above Qt content. Keep the two decorations
    // click-through and let the underlying tile handle all pointer events.
    property Item hoverTile: null
    Window {
        transientParent: view
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        color: "transparent"
        readonly property bool hovered: !!view.hoverTile && !view.hoverTile.dragging && view.hoverTile.width > 50
        visible: view.visible && view.opened && ((!view.positionHelpers && view.preparing) || hovered)
        opacity: hovered ? 1 : 0
        width: 22; height: 22
        Binding on x {
            when: view.positionHelpers
            restoreMode: Binding.RestoreNone
            value: view.x + (view.hoverTile ? view.hoverTile.screenX + view.hoverTile.width - 26 : 0)
        }
        Binding on y {
            when: view.positionHelpers
            restoreMode: Binding.RestoreNone
            value: view.y + (view.hoverTile ? view.hoverTile.screenY + 4 : 0)
        }
        Rectangle {
            anchors.fill: parent; radius: Look.sq ? 0 : 11
            color: view.hoverTile?.closeHovered ? "#e06c75" : Look.macMode ? pal.surface : Qt.rgba(0, 0, 0, 0.6)
            MIcon { anchors.centerIn: parent; size: 13; name: "close"; glyph: String.fromCodePoint(0xF0156); color: Look.macMode && !view.hoverTile?.closeHovered ? pal.fg : "white" }
        }
    }
    Window {
        transientParent: view
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        color: "transparent"
        id: searchWindow
        // During preparation progress (and therefore opacity) is zero.
        // Keep the same HWND into the first visible sample of the spring.
        property bool preflight: false
        visible: view.visible && view.opened && (preflight || (!view.preparing && view.progress > 0))
        onVisibleChanged: if (!searchWindow.visible) preflight = false
        onOpacityChanged: if (preflight && searchWindow.opacity > 0) preflight = false
        width: search.width; height: search.height
        Binding on x {
            when: view.positionHelpers
            restoreMode: Binding.RestoreNone
            value: view.x + (view.width - searchWindow.width) / 2
        }
        Binding on y {
            when: view.positionHelpers
            restoreMode: Binding.RestoreNone
            value: view.y + (view.height - view.wsHeight) / 2 - searchWindow.height - 16 + (1 - view.progress) * -20
        }
        opacity: view.progress
        Rectangle {
            id: search
            width: 460; height: 50; radius: Look.sq ? 0 : (25)
            ShellGlass { id: surfaceGlass; sampleInk: Look.golden; dark: !Look.golden || !pal.light }
            color: pal.surface
            border.width: Look.golden && surfaceGlass.painted ? 0 : 1; border.color: pal.line
            Row {
                anchors.verticalCenter: parent.verticalCenter; x: 8; spacing: 10
                Rectangle { width: 34; height: 34; radius: Look.sq ? 0 : (17); color: pal.container
                    MIcon { anchors.centerIn: parent; size: 18; name: "search"; glyph: String.fromCodePoint(0xF0349); color: pal.inkContainer } }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: search.width - 130; elide: Text.ElideRight
                    text: view.query !== "" ? view.query : Tr.t("Type to find a window")
                    color: view.query !== "" ? pal.fg : pal.dim
                    font.family: Fonts.main; font.pixelSize: 14
                }
            }
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                height: 30; width: cnt.implicitWidth + 20; radius: Look.sq ? 0 : (15); color: pal.card
                Text { id: cnt; anchors.centerIn: parent; color: pal.dim; font.family: Fonts.main; font.pixelSize: 11
                    text: view.query !== "" ? view.found.length + " " + Tr.t("found") : view.wins.length + " " + Tr.t("windows") }
            }
        }
    }
}
