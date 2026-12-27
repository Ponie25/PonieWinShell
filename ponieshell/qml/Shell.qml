import QtQuick
import PonieShell.Backend 1.0

// Root host for PonieShell standalone Qt6 Quick shell (mirrors Quickshell ShellRoot).
// Must be QtObject (not Item) so child Windows are independent top-level windows.
QtObject {
    id: root
    // bin/rice-update watch: first look after login, then check the configured interval.
    property Timer updates: Timer {
        property bool first: true
        interval: first ? 45000 : 30000
        repeat: true
        running: typeof ConfigBackend.checkUpdates === "function" && ConfigBackend.updateWatch
        onTriggered: { first = false; ConfigBackend.checkUpdates(0) }
    }
    // The Settings window uses a separate engine. Share only the live
    // color, never replace the user's saved DarkShadow palette.
    property Binding activeAccent: Binding {
        target: ConfigBackend
        property: "vibeAccent"
        value: Look.macMode ? Look.accent.toString() : ""
    }
    property Binding frameRate: Binding {
        target: Look
        property: "fps"
        value: {
            const limit = ConfigBackend.animationFps
            const local = ConfigBackend.desktopConfig.fps
            if (!Number.isFinite(local) || local <= 0) return limit
            return limit ? Math.min(limit, local) : local
        }
    }
    property Binding widgetsCovered: Binding {
        target: Look
        property: "covered"
        value: WmBackend.tiled && !ConfigBackend.desktopConfig.editing
    }
    property Bar barWindow: Bar {
        id: mainBar
        verticalWindow: vertical ? root.sideBar?.item ?? null : null
        widgetStats: root.desktop?.item?.wantsStats ?? false
        onFocusedIdChanged: Qt.callLater(root.stackBar)
    }
    property VolumeOsd volumeOsd: VolumeOsd { host: mainBar; islandTakes: mainBar.islandVolume }
    property Loader wallpaperMotion: Loader {
        id: ripple
        active: false
        onStatusChanged: if (status === Loader.Error) ConfigBackend.wallpapers.transitionReady()
    }
    property Connections wallpaperEvents: Connections {
        target: ConfigBackend.wallpapers
        ignoreUnknownSignals: true
        function onTransitionRequested(previous, next, duration) {
            ripple.active = false
            if (!Look.motionEnabled || Look.sq) {
                ConfigBackend.wallpapers.transitionReady()
                return
            }
            ripple.setSource("WallpaperTransition.qml", {host: mainBar, previous, next, duration})
            ripple.active = true
        }
        function onApplied(ok) {
            if (!ok || !ripple.item?.started) ripple.active = false
            else ripple.item.applied = true
        }
    }
    property Connections wallpaperFrames: Connections {
        target: ripple.item
        function onReady() { ConfigBackend.wallpapers.transitionReady() }
        function onFinished() { ripple.active = false }
    }
    property Loader cover: Loader {
        parent: mainBar.contentItem
        active: Vibe.cover && Player.art !== ""
        source: "VibeCover.qml"
    }
    property Loader edge: Loader {
        property bool want: Vibe.edge
        active: false
        onWantChanged: root.vibeSurface(edge, "VibeEdge.qml")
        Component.onCompleted: if (!active) root.vibeSurface(this, "VibeEdge.qml")
    }
    property Loader weather: Loader {
        property bool want: Vibe.fall !== "" && !Look.lite
        active: false
        onWantChanged: root.vibeSurface(weather, "VibeWeather.qml")
        Component.onCompleted: if (!active) root.vibeSurface(this, "VibeWeather.qml")
    }
    property Loader lyrics: Loader {
        property bool want: Vibe.lyrics
        active: false
        onWantChanged: root.vibeSurface(lyrics, "VibeLyrics.qml")
        Component.onCompleted: if (!active) root.vibeSurface(this, "VibeLyrics.qml")
    }
    function vibeSurface(loader, file) {
        if (!loader) return
        if (loader.want) loader.setSource(file, {host: mainBar})
        loader.active = loader.want
    }
    property Loader desktop: Loader {
        parent: mainBar.contentItem
        readonly property var cfg: ConfigBackend.desktopConfig
        readonly property bool wanted: cfg.editing === true || cfg.clock?.enabled === true ||
            Object.keys(cfg.widgets || {}).some(k => cfg.widgets[k]?.enabled === true)
        active: false
        onWantedChanged: Qt.callLater(sync)
        Component.onCompleted: sync()
        function sync() {
            if (!wanted) { active = false; return }
            if (active) return
            setSource("Desktop.qml", {host: mainBar, dockRef: Qt.binding(() => root.dockLoader?.item ?? null)})
            active = true
        }
    }

    // niri 8ed0da4 renders Layer::Top above the overview. Windows can move
    // the full-screen tool above both no-activate windows on reactivation.
    function stackBar() {
        if (dockLoader?.item) dockLoader.item.stackDock()
        if (mainBar.visible && mainBar.on) {
            mainBar.raise()
            mainBar.update()
        }
        if (corner.visible) corner.raise()
    }

    // niri 8ed0da4 is_inside_hot_corner / on_pointer_motion. A native 1x1
    // target works even if the bar is hidden or docked on another edge.
    property Window corner: Window {
        id: corner
        // Win32 keeps owned windows above their owner when AppBar is reasserted.
        transientParent: mainBar.visible ? mainBar : null
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        x: mainBar.screenX
        y: mainBar.screenY
        width: 1
        height: 1
        color: "#101114"
        visible: !mainBar.fullscreenActive && ConfigBackend.overviewConfig.enabled
        property bool inside: false
        onVisibleChanged: if (!visible) inside = false
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: {
                if (corner.inside) return
                corner.inside = true
                if (!overview.item) overview.active = true
                else if (overview.item.visible) overview.item.toggle()
                else overview.present()
            }
            onExited: corner.inside = WmBackend.atCorner(corner.x, corner.y)
        }
    }
    // Prime the same cached PaintDesktop image that Overview uses on first open.
    // Drop this reference once Overview owns it. Never capture application windows.
    property Image overviewBackdrop: Image {
        visible: false
        asynchronous: true
        cache: true
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: Math.ceil(mainBar.screenW * 0.5)
        source: typeof WmBackend.overviewWallpaper === "function" && ConfigBackend.overviewConfig.enabled
                && !root.overview?.item?.wallpaperReady
                ? WmBackend.overviewWallpaper(mainBar.screenX, mainBar.screenY, mainBar.screenW, mainBar.screenH) : ""
    }
    property Loader overview: Loader {
        id: overview
        parent: mainBar.contentItem
        active: false
        source: "Overview.qml"
        function restack() { Qt.callLater(root.stackBar) }
        onLoaded: {
            item.finished.connect(restack)
            item.restackRequested.connect(restack)
            present()
        }
        function present() {
            item.present(mainBar)
            restack()
        }
    }

    readonly property bool vbWant: mainBar.vertical && mainBar.bc.enabled !== false
    property Timer vbOff: Timer { interval: 2500; onTriggered: root.sideBar.active = false }
    onVbWantChanged: {
        if (vbWant) { vbOff.stop(); sideBar.active = true }
        else vbOff.restart()
    }
    property Loader sideBar: Loader {
        parent: mainBar.contentItem
        active: false
        sourceComponent: VBar { host: mainBar }
    }
    readonly property bool frameWanted: vbWant ? !!sideBar.item?.showFrame
        : mainBar.framed && mainBar.on && mainBar.shownBar && mainBar.swap < 0.5
    onFrameWantedChanged: if (frameWanted) frameLoader.active = true
    property Loader frameLoader: Loader {
        parent: mainBar.contentItem
        active: false
        sourceComponent: ScreenFrame {
            host: mainBar
            onFinished: Qt.callLater(frameLoader.unload)
        }
        function unload() { if (!root.frameWanted) active = false }
    }
    Component.onCompleted: {
        if (vbWant) sideBar.active = true
        if (frameWanted) frameLoader.active = true
    }

    property Loader dockLoader: Loader {
        parent: mainBar.contentItem
        active: false
        readonly property bool wanted: ConfigBackend.desktopConfig.dock.enabled === true
        function sync() {
            if (wanted === active) return
            if (wanted) {
                // A static Dock component imports QtQuick.Effects even with the loader off.
                setSource("Dock.qml", {
                    host: mainBar,
                    dc: Qt.binding(() => ConfigBackend.desktopConfig.dock),
                    ic: Qt.binding(() => ConfigBackend.desktopConfig.icons),
                    barFill: Qt.binding(() => (root.vbWant && root.sideBar.item ? root.sideBar.item : mainBar).bg),
                    barLine: Qt.binding(() => (root.vbWant && root.sideBar.item ? root.sideBar.item : mainBar).line)
                })
                active = true
            } else {
                active = false
                AppBarBackend.releaseWindow("dock")
                ActiveWindowBackend.watchDock(false)
            }
        }
        onWantedChanged: sync()
        Component.onCompleted: sync()
    }

    component ShotLoader: Loader {
        id: host
        parent: mainBar.contentItem
        active: false
        function present(data) {
            active = true
            if (item) item.showShot(data)
            else if (source.toString().endsWith("/Snip.qml")) CaptureBackend.release()
        }
        Connections {
            target: host.item
            ignoreUnknownSignals: true
            function onFinished() { host.active = false }
        }
    }
    property ShotLoader selection: ShotLoader { source: "Snip.qml" }
    property ShotLoader preview: ShotLoader { source: "ShotCard.qml" }
    property ShotLoader editor: ShotLoader { source: "ShotEditor.qml" }
    property ShotLoader result: ShotLoader { source: "SnipResult.qml" }
    property ShotLoader pins: ShotLoader { source: "ShotPin.qml" }
    property Connections capture: Connections {
        target: CaptureBackend
        function onPresent(kind, data) {
            if (kind === "snip") root.selection.present(data)
            else if (kind === "card") root.preview.present(data)
            else if (kind === "edit") root.editor.present(data)
            else if (kind === "color") root.result.present(data)
            else if (kind === "pin") root.pins.present(data)
        }
    }
}
