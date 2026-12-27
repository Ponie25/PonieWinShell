import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import PonieShell.Backend 1.0
import "BarGroups.js" as BarGroups

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Bar.qml
// Runs directly on Qt6 Quick (Windows) with Win32 SHAppBarMessage & Komorebi IPC.
Window {
    id: bar
    property var verticalWindow: null
    function acceptsControl(point) {
        if (!Look.golden || !visible || fullscreenActive || bc.enabled === false) return false
        const win = vertical ? verticalWindow : bar
        if (!win?.visible) return false
        const local = win.contentItem.mapFromGlobal(point.x, point.y)
        if (!win.contentItem.contains(local)) return false
        return vertical || (atBottom ? local.y >= height - hitDepth : local.y < hitDepth)
    }
    property real screenX: Screen.virtualX
    property real screenY: Screen.virtualY
    property real screenW: Screen.width
    property real screenH: Screen.height

    // ---------- settings (~/.config/rice/bar.json via ConfigBackend) ----------
    readonly property var bc: {
        try { return JSON.parse(ConfigBackend.barConfigJson) } catch (e) { return ({}) }
    }
    readonly property bool vertical: bc.position === "left" || bc.position === "right"
    readonly property bool on: bc.enabled !== false && !vertical
    readonly property bool ghostOnly: bc.enabled !== false && vertical
    property real barK: on ? 1 : 0
    Behavior on barK { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }

    // 9 bar styles with exact transition from Bar.qml:45-67
    readonly property string want: bc.style === "google" || bc.style === undefined ? "dynamic"
        : (["flat", "islands", "pills", "notch", "island", "edge", "frame", "floating"].indexOf(bc.style) >= 0 ? bc.style : "dynamic")
    property string sty: want
    property real swap: 0
    property bool styReady: false
    onWantChanged: {
        if (!styReady || !Look.motionEnabled) { sty = want; return }
        if (want !== sty) styAnim.restart()
    }
    readonly property bool wantBottom: bc.position === "bottom"
    property bool atBottom: wantBottom
    onWantBottomChanged: {
        if (!styReady || !Look.motionEnabled) { atBottom = wantBottom; return }
        if (wantBottom !== atBottom) styAnim.restart()
    }
    Timer { running: true; interval: 1200; onTriggered: { bar.sty = bar.want; bar.atBottom = bar.wantBottom; bar.styReady = true } }
    SequentialAnimation {
        id: styAnim
        NumberAnimation { target: bar; property: "swap"; to: 1; duration: Look.motionDuration(170); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.accel }
        ScriptAction { script: { bar.sty = bar.want; bar.atBottom = bar.wantBottom } }
        PauseAnimation { duration: Look.motionDuration(60) }
        NumberAnimation { target: bar; property: "swap"; to: 0; duration: Look.motionDuration(520); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel }
    }

    readonly property bool notch: sty === "notch"
    readonly property bool logoMove: bc.logo_move === true
    readonly property bool hug: sty === "edge"
    readonly property bool hugFrame: hug && bc.edge_frame !== false
    readonly property color frameFill: body.frameFill
    readonly property color notchColor: body.notchFill
    readonly property color edgeColor: body.hfill
    readonly property bool framed: sty === "frame"
    readonly property bool card: sty === "floating"
    readonly property bool dyn: sty === "dynamic" || hug || framed || card
    readonly property bool goo: dyn

    NPal {
        id: gp
        theme: "shell"
        // A floating bar has no shared background under the centre probe.
        // The clock itself can cover that pixel during a live theme switch.
        backgroundTone: Look.golden && (barLens.backgroundTone < 0 || (!bar.oneSurface && Look.lumGrid.length > 0))
            ? Look.lumAt(0, bar.atBottom ? bar.screenH - bar.barH - bar.gap : bar.gap,
                         bar.screenW, bar.barH, bar.screenW, bar.screenH)
            : barLens.backgroundTone
        alpha: Look.golden ? bar.lensOpacity : Math.min(1, bar.alpha + 0.04)
    }
    readonly property var gpal: Look.golden && vertical && verticalWindow ? verticalWindow.gpal : gp
    readonly property bool hideOn: bc.autohide === true
    readonly property bool shadowOn: bc.shadow !== false && Look.shadows && Look.shadowBar
    property bool peek: false
    readonly property bool shownBar: !hideOn || peek || !on
    Timer { id: leaveT; interval: 700; onTriggered: bar.peek = false }
    readonly property bool island: sty === "island"
    readonly property bool floating: sty !== "flat" && sty !== "frame"

    function noClock(l) { return (l || []).map(function(m) { return m === "clock" ? "island" : m }) }
    readonly property var layRaw: bc.layout ? ({ left: noClock(bc.layout.left), center: noClock(bc.layout.center), right: noClock(bc.layout.right) })
        : ({ left: ["launcher", "workspaces", "title"], center: ["island"], right: ["music", "tray", "volume", "bluetooth", "network", "battery", "notifications", "power"] })
    function laid(l, k) { return (l.left || []).indexOf(k) >= 0 || (l.center || []).indexOf(k) >= 0 || (l.right || []).indexOf(k) >= 0 }
    function withIsland(c) { const a = (c || []).slice(); a.splice(Math.floor(a.length / 2), 0, "island"); return a }
    readonly property var lay: dyn && bc.island_off !== true && !laid(layRaw, "island")
        ? ({ left: layRaw.left || [], center: withIsland(layRaw.center), right: layRaw.right || [] }) : layRaw
    readonly property bool hasIsland: on && laid(lay, "island")
    readonly property bool islandVolume: hasIsland && islSlot !== null && bc.island_dynamic !== false && bc.island_volume !== false
    property Item islSlot: null

    readonly property int barH: bc.height ? Number(bc.height) : 38
    readonly property int traySize: Math.min(barH - 8, bc.tray_size ? Number(bc.tray_size) : 18)
    readonly property int nws: bc.workspaces ? Number(bc.workspaces) : 4
    readonly property string wsStyle: ["pacman", "letters", "numbers", "lines", "squares", "rings", "bubbles", "numpills"].indexOf(bc.ws_style) >= 0 ? bc.ws_style : "dots"
    readonly property string wsAnim: ["smooth", "snappy"].indexOf(bc.ws_anim) >= 0 ? bc.ws_anim : "bouncy"
    readonly property int wsEase: wsAnim === "bouncy" ? (Look.liquid && !Look.golden ? Easing.OutCubic : Easing.OutBack) : (wsAnim === "snappy" ? Easing.OutQuint : Easing.OutCubic)
    readonly property int wsDur: wsAnim === "snappy" ? 150 : (wsAnim === "smooth" ? 340 : 260)

    readonly property var logos: ({
        tux: 0xF17C, arch: 0xF303, gentoo: 0xF30D, fedora: 0xF30A, debian: 0xF306, ubuntu: 0xF31B, nixos: 0xF313,
        cachyos: 0xF385, endeavouros: 0xF322, manjaro: 0xF312, linuxmint: 0xF30E, opensuse: 0xF314, void: 0xF32E,
        alpine: 0xF300, pop: 0xF32A, kali: 0xF327, centos: 0xF304, raspbian: 0xF315, elementary: 0xF309, zorin: 0xF32F,
        nobara: 0xF380, artix: 0xF31F, slackware: 0xF318, garuda: 0xF303, mageia: 0xF310, rocky: 0xF32B
    })
    readonly property string logoColor: bc.logo_color || "default"
    function logoPal(kind) {
        const k = logoColor, a = gp.primary
        const P = {
            white: ["#ffffff", "#e6e6ec", "#9c9caa", "#d8d8e0"],
            gold: ["#fff6e4", "#ffb35c", "#ff8a3d", "#ff9d4d"],
            ice: ["#f2fbff", "#7fd0ff", "#3d6bff", "#6fbfff"],
            rose: ["#fff0f5", "#ff7aa8", "#8a3dff", "#ff6f9f"],
            violet: ["#f6f0ff", "#b58cff", "#5b3dff", "#9d7bff"]
        }
        if (k === "theme") return [Qt.lighter(a, 1.5), a, Qt.darker(a, 1.7), a]
        if (P[k]) return P[k]
        return kind === "moon" ? ["#ffffff", "#b9bfd8", "#8a93d8", "#cfd6ff"] : ["#fff6e4", "#ffb35c", "#a46bff", "#ff9d4d"]
    }
    readonly property string logoKey: {
        const k = bc.logo || "auto"
        if (k === "apps" || k === "blackhole" || k === "moon") return k
        if (k !== "auto") return logos[k] !== undefined ? k : "apps"
        return "blackhole"
    }

    readonly property color fg: Look.golden ? (gpal.light ? Qt.rgba(0, 0, 0, 0.88) : "white") : goo ? gpal.fg : "#F6F5F4"
    readonly property color dim: Look.liquid ? fg : goo ? gp.dim : Qt.rgba(0.965, 0.961, 0.957, 0.66)
    readonly property color line: goo || Look.golden ? "transparent" : Qt.rgba(1, 1, 1, 0.09)
    readonly property real alpha: Look.flat ? 1 : (bc.opacity !== undefined ? Number(bc.opacity) : 0.72)
    // Bar transparency scales only the lens. Foreground, geometry and popups stay independent.
    readonly property real lensOpacity: Look.golden && !Look.reduceGlass ? Look.glassOpacity * alpha : Look.glassOpacity
    readonly property bool oneSurface: Look.golden && (sty === "flat" || sty === "island" || framed || card)
    readonly property color bg: Look.sq ? gp.minSurface : (goo ? gp.surface : Qt.rgba(0.05, 0.05, 0.05, alpha))
    readonly property real gap: hug ? 3 : (floating ? 8 : 0)
    readonly property real windowGap: (bc.window_gap !== undefined && bc.window_gap !== null && Number.isFinite(Number(bc.window_gap)))
        ? Math.max(0, Math.min(24, Number(bc.window_gap))) : gap
    readonly property real reservedDepth: barH + gap + windowGap

    // ---------- Window geometry (compact swapchain -> ultra-low RAM, 100% click-through below bar) ----------
    // Drawing room only. hitDepth and the AppBar reservation stay unchanged.
    readonly property real islandShadow: Look.golden && shadowOn && hasIsland ? Look.shadowSize * 0.5 : 0
    readonly property real windowStripH: Math.max(reservedDepth, barH + gap * 2 + 12,
        barH + gap + Math.ceil(islandShadow + Math.round(islandShadow * 0.25)))
    // Yield the topmost HWND (including its hover strip) without changing
    // the AppBar reservation or the configured bar/ghost state.
    readonly property bool fullscreenActive: ActiveWindowBackend.fullScreen
    visible: !fullscreenActive && (on || ghostOnly || barK > 0.01)
    onFullscreenActiveChanged: if (fullscreenActive) { leaveT.stop(); peek = false }
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool | Qt.WindowDoesNotAcceptFocus
    x: Math.round(screenX)
    y: Math.round(atBottom ? (screenY + screenH - windowStripH) : screenY)
    width: Math.round(screenW)
    height: Math.round(windowStripH)

    // Keep Win32 SHAppBarMessage reservation synchronized with reservedDepth & position
    // hitNone / hitBar / hitStrip in Bar.qml. Expanded cards own their HWND.
    readonly property real hitDepth: !on && barK <= 0.01 ? 0 : (shownBar ? reservedDepth : 3)
    function syncInput() {
        AppBarBackend.setInputDepth(hitDepth, atBottom, (shadowOn && shownBar && !framed) || swap !== 0 || slideBar.running)
    }
    onWidthChanged: Qt.callLater(syncInput)
    onHeightChanged: Qt.callLater(syncInput)
    onHitDepthChanged: Qt.callLater(syncInput)
    onShadowOnChanged: Qt.callLater(syncInput)
    onFramedChanged: Qt.callLater(syncInput)
    onSwapChanged: if (swap === 0 || !styAnim.running) Qt.callLater(syncInput)
    function syncAppBar() {
        Qt.callLater(syncInput)
        const edge = atBottom ? "bottom" : "top"
        AppBarBackend.setReservation(edge, reservedDepth, on && !hideOn)
    }
    onReservedDepthChanged: syncAppBar()
    onAtBottomChanged: syncAppBar()
    onOnChanged: syncAppBar()
    onHideOnChanged: syncAppBar()
    Component.onCompleted: Qt.callLater(syncAppBar)

    HoverHandler {
        enabled: bar.hideOn
        onHoveredChanged: { if (hovered) { leaveT.stop(); bar.peek = true } else leaveT.restart() }
    }

    // ---------- System state ----------
    readonly property bool hasTray: on && laid(lay, "tray") && typeof ActiveWindowBackend.refreshTray === "function"
    readonly property var trayPins: Array.isArray(bc.tray_pins) ? bc.tray_pins : []
    readonly property var pinnedTray: trayItems.filter(it => trayPins.includes(it.pin))
        .sort((a, b) => trayPins.indexOf(a.pin) - trayPins.indexOf(b.pin))
    onHasTrayChanged: if (!hasTray && trayFlyout.item) trayFlyout.item.dismiss()
    readonly property var trayItems: {
        if (!hasTray) return []
        const all = JSON.parse(ActiveWindowBackend.trayJson || "[]")
        const net = laid(lay, "network"), bt = laid(lay, "bluetooth")
        return all.filter(function(it) {
            if (bar.trayPins.includes(it.pin)) return true
            const k = it.title.toLowerCase()
            if (net && /nm-applet|networkmanager|network manager|nm-tray|connman/.test(k)) return false
            if (bt && /blueman|bluetooth/.test(k)) return false
            return true
        })
    }
    Timer {
        interval: 3000; repeat: true; triggeredOnStart: true
        running: bar.hasTray
        onTriggered: ActiveWindowBackend.refreshTray(false)
    }
    readonly property int focusedId: Wm.focusedId
    function occupied(id) { return Wm.occupied(id) }
    function maxWs() { return Wm.maxWs(bar.nws) }
    function goWs(id) { Wm.goWs(id, bar.nws) }

    readonly property var player: Player.playing ? Player : null
    readonly property string track: Player.playing ? ((Player.artist ? Player.artist + " - " : "") + (Player.title || "")) : ""
    readonly property real vol: Vol.level
    readonly property bool muted: Vol.muted

    readonly property bool hasBatt: PowerBackend.hasBatt
    readonly property real battPct: PowerBackend.battPct
    readonly property bool charging: PowerBackend.charging
    readonly property bool plugged: PowerBackend.plugged

    readonly property bool recOn: ConfigBackend.recording === true
    readonly property string recTime: {
        if (!recOn || !ConfigBackend.recordSince) return "00:00:00"
        const t = Math.max(0, Math.floor(now.getTime() / 1000 - ConfigBackend.recordSince))
        return two(Math.floor(t / 3600)) + ":" + two(Math.floor(t / 60) % 60) + ":" + two(t % 60)
    }
    onRecOnChanged: if (recOn) now = new Date()
    readonly property bool micMuted: Vol.micMuted

    property var now: new Date()
    Timer {
        interval: bar.recOn || bc.seconds === true ? 1000 : 15000
        running: bar.on || bar.ghostOnly
        repeat: true
        triggeredOnStart: true
        onTriggered: bar.now = new Date()
    }
    function two(n) { return n < 10 ? "0" + n : "" + n }
    readonly property string days: "SunMonTueWedThuFriSat"
    readonly property string months: "JanFebMarAprMayJunJulAugSepOctNovDec"
    readonly property bool h12: ConfigBackend.regionConfig.clock === "12"
    readonly property string timeText: (h12 ? ((now.getHours() + 11) % 12 + 1) : two(now.getHours())) + ":" + two(now.getMinutes())
        + (bc.seconds === true ? ":" + two(now.getSeconds()) : "") + (h12 ? (now.getHours() < 12 ? " AM" : " PM") : "")
    readonly property string dateText: days.substr(now.getDay() * 3, 3) + " " + now.getDate() + " " + months.substr(now.getMonth() * 3, 3)

    // ---------- Modules ----------
    // RustyMacOS pops.rs draw_bar: the selected mark belongs to the open
    // menu, including keyboard opens and pointer moves into its popup.
    function menuOpen(n) {
        switch (n) {
        case "launcher": return !!launcherPanel.item?.open
        case "volume": return !!volumeMenu.item?.open
        case "network": return !!wifiMenu.item?.open
        case "bluetooth": return !!bluetoothMenu.item?.open
        case "power": return !!powerPanel.item?.open
        case "notifications": return nf.history
        case "date": return popOpen && popLoader.item.popup.kind === "calendar"
        case "sysmon": return popOpen && popLoader.item.popup.kind === "system"
        case "weather": case "music": return popOpen && popLoader.item.popup.kind === n
        default: return false
        }
    }
    function menuHover(n) {
        return ["launcher", "volume", "network", "bluetooth", "power", "notifications",
                "date", "sysmon", "weather", "music", "media", "clock"].includes(n)
    }
    function compFor(n) {
        switch (n) {
        case "launcher": return mLauncher
        case "workspaces": return mWorkspaces
        case "title": return mTitle
        case "media": return mMedia
        case "clock": return mClock
        case "tray": return mTray
        case "volume": return mVolume
        case "network": return mNetwork
        case "bluetooth": return mBluetooth
        case "battery": return mBattery
        case "notifications": return mNotify
        case "power": return mPower
        case "island": return mIsland
        case "weather": return mWeather
        case "focus": return mFocus
        case "sysmon": return mSysmon
        case "visualizer": return mViz
        case "music": return mMusic
        }
        return null
    }

    Component {
        id: mLauncher
        Item {
            property bool shown: true
            width: bar.goo ? bar.barH - 8 : (bar.logoKey === "blackhole" ? 34 : bar.logoKey === "moon" ? 28 : 22)
            height: bar.barH
            Rectangle {
                visible: bar.goo
                anchors.centerIn: parent
                width: parent.width; height: width
                radius: Look.sq ? 0 : (lm.pressed ? width * 0.3 : width / 2)
                color: gp.mono ? gp.container : gp.primary
                scale: lm.containsMouse ? 1.06 : 1
                Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(180); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
            }
            MIcon {
                visible: bar.logoKey === "apps"
                anchors.centerIn: parent
                name: "apps"; glyph: String.fromCodePoint(0xF003B); size: 18
                color: bar.goo ? (gp.mono ? gp.inkContainer : gp.inkPrimary) : (lm.containsMouse ? bar.fg : bar.dim)
                scale: lm.containsMouse ? 1.12 : 1
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
            }
            Loader {
                anchors.centerIn: parent
                active: bar.logoKey === "blackhole"
                sourceComponent: BlackHoleMark {
                    size: bar.goo ? bar.barH - 2 : 36
                    extras: false
                    readonly property var pl: bar.logoPal("blackhole")
                    hot: pl[0]; warm: pl[1]; cool: pl[2]; glowColor: pl[3]
                    running: visible && !Look.lite && (lm.containsMouse || bar.logoMove)
                    scale: lm.containsMouse ? 1.15 : 1
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                }
            }
            Loader {
                anchors.centerIn: parent
                active: bar.logoKey === "moon"
                sourceComponent: MoonMark {
                    size: bar.goo ? bar.barH - 8 : 28
                    extras: false
                    readonly property var pl: bar.logoPal("moon")
                    moonTop: pl[0]; moonBottom: pl[1]; glowColor: pl[3]
                    running: visible && !Look.lite && (lm.containsMouse || bar.logoMove)
                    scale: lm.containsMouse ? 1.15 : 1
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                }
            }
            Text {
                id: logoGlyph
                visible: bar.logoKey !== "apps" && bar.logoKey !== "blackhole" && bar.logoKey !== "moon"
                // AppIcon.qml @ f311fd2: center the ink, not the font's advance box.
                readonly property bool isArch: bar.logoKey === "arch"
                TextMetrics { id: logoMetrics; font: logoGlyph.font; text: logoGlyph.text }
                readonly property rect ink: logoMetrics.tightBoundingRect
                anchors.centerIn: parent
                anchors.alignWhenCentered: !isArch
                anchors.horizontalCenterOffset: isArch ? ((width - ink.width) / 2 - ink.x) * scale : 1
                anchors.verticalCenterOffset: isArch ? ((height - ink.height) / 2 - baselineOffset - ink.y) * scale : 0
                text: bar.logos[bar.logoKey] !== undefined ? String.fromCodePoint(bar.logos[bar.logoKey]) : ""
                font.family: Fonts.icons; font.pixelSize: bar.goo ? 17 : 18
                color: bar.goo ? (gp.mono ? gp.inkContainer : gp.inkPrimary) : bar.fg
                scale: lm.containsMouse ? 1.15 : 1
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
            }
            MouseArea {
                id: lm; objectName: "launcherMouse"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { Sfx.play("click"); ConfigBackend.runAction("launcher") }
            }
        }
    }

    Component {
        id: mWorkspaces
        WsStrip { host: bar }
    }

    Component {
        id: mTitle
        Item {
            id: tt
            readonly property string title: ActiveWindowBackend.title
            readonly property string appIcon: ActiveWindowBackend.iconUrl
            readonly property bool shown: title !== ""
            readonly property string side: bar.bc.title_icon === "left" || bar.bc.title_icon === "off" ? bar.bc.title_icon : "right"
            height: bar.barH
            width: Math.min(tTxt.implicitWidth, Math.max(120, bar.width * 0.2)) + (ic.visible ? 24 : 0)
            Text {
                id: tTxt
                anchors.verticalCenter: parent.verticalCenter
                x: ic.visible && tt.side === "left" ? 24 : 0
                width: Math.min(implicitWidth, Math.max(120, bar.width * 0.2))
                elide: Text.ElideRight
                text: tt.title
                color: Look.golden ? bar.fg : bar.dim
                font.family: Fonts.main
                font.pixelSize: Look.golden ? Math.round(12.5) : 12
                font.weight: Look.golden ? 700 : Font.Normal
            }
            Image {
                id: ic
                visible: tt.appIcon !== "" && tt.side !== "off" && status === Image.Ready
                anchors.verticalCenter: parent.verticalCenter
                x: tt.side === "left" ? 0 : tTxt.width + 8
                width: 16; height: 16
                sourceSize.width: 32; sourceSize.height: 32
                asynchronous: true; cache: true; smooth: true; mipmap: true; fillMode: Image.PreserveAspectFit
                source: tt.appIcon
                opacity: visible ? 1 : 0
                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
            }
        }
    }

    Component {
        id: mMedia
        Text {
            id: mt
            readonly property bool shown: bar.track !== ""
            height: bar.barH; verticalAlignment: Text.AlignVCenter
            width: Math.min(implicitWidth, 220); elide: Text.ElideRight
            property string keep: ""
            Component.onCompleted: keep = bar.track
            Connections { target: bar; function onTrackChanged() { if (bar.track !== "") mt.keep = bar.track } }
            textFormat: Text.PlainText
            text: "\u266a  " + keep
            color: bar.dim; font.family: Fonts.main; font.pixelSize: 12
        }
    }

    Component {
        id: mClock
        Item {
            property bool shown: true; height: bar.barH
            width: bar.goo ? gRow.width + 8 : Math.max(ct.implicitWidth, cd.implicitWidth) + 12
            Row {
                id: gRow; visible: bar.goo; anchors.centerIn: parent; spacing: 8
                Text { anchors.verticalCenter: parent.verticalCenter; text: bar.timeText; color: Look.golden ? bar.fg : gp.inkContainer
                    font.family: Fonts.main; font.pixelSize: Look.golden ? Math.round(12.5) : 15; font.weight: Look.golden ? 520 : Font.DemiBold }
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 4; height: 4; radius: Look.sq ? 0 : 2; color: gp.inkContainer; opacity: 0.5 }
                Text { anchors.verticalCenter: parent.verticalCenter; text: bar.dateText; color: Look.golden ? bar.fg : gp.inkContainer; opacity: Look.golden ? 1 : 0.8
                    font.family: Fonts.main; font.pixelSize: 13; font.weight: Look.golden ? 520 : Font.Medium }
            }
            Text {
                id: ct; visible: !bar.goo; anchors.centerIn: parent; text: bar.timeText; color: bar.fg; font.family: Fonts.main; font.pixelSize: Look.golden ? Math.round(12.5) : 14; font.weight: Look.golden ? 520 : Font.Medium
                opacity: cm.containsMouse ? 0 : 1; scale: cm.containsMouse ? 0.9 : 1
                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200); easing.type: Easing.OutCubic } }
            }
            Text {
                id: cd; visible: !bar.goo; anchors.centerIn: parent; text: bar.dateText; color: bar.fg; font.family: Fonts.main; font.pixelSize: Look.golden ? Math.round(12.5) : 14; font.weight: Look.golden ? 520 : Font.Medium
                opacity: cm.containsMouse ? 1 : 0; scale: cm.containsMouse ? 1 : 1.1
                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200); easing.type: Easing.OutCubic } }
            }
            MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { Sfx.play("click"); isl.openInfo("today", true) } }
        }
    }

    // rice-desktop/Bar.qml mTray @ f311fd2 with a Windows overflow button.
    component TrayButton: Item {
        id: ti
        required property var modelData
        property bool grid: false
        width: grid ? Math.max(44, bar.traySize + 24) : bar.traySize
        height: grid ? width : bar.barH
        Accessible.role: Accessible.Button
        Accessible.name: modelData.title
        Accessible.onPressAction: invoke(false)
        function invoke(menu) {
            const anchor = grid ? mapToGlobal(width / 2, 0).x - bar.screenX : mapToItem(bar.contentItem, width / 2, 0).x
            linuxTrayMenu.centerX = anchor
            ActiveWindowBackend.trayAction(modelData.id, menu)
            if (grid) trayFlyout.item?.dismiss()
        }
        Controls.ToolTip.visible: tm.containsMouse
        Controls.ToolTip.delay: 550
        Controls.ToolTip.text: modelData.title
        Rectangle {
            anchors.fill: parent; anchors.margins: 1; radius: Look.sq ? 0 : 8
            color: gp.card; visible: ti.grid && tm.containsMouse
        }
        Image {
            id: pic
            anchors.centerIn: parent; width: bar.traySize; height: width
            source: ti.modelData.icon; fillMode: Image.PreserveAspectFit
            scale: tm.containsMouse ? 1.15 : 1
            Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
        }
        Text {
            visible: pic.status !== Image.Ready; anchors.centerIn: parent
            text: ti.modelData.title.trim().charAt(0).toUpperCase()
            color: ti.grid ? gp.fg : bar.fg; font.family: Fonts.main; font.pixelSize: bar.traySize
        }
        MouseArea {
            id: tm; anchors.fill: parent; hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: function(m) { ti.invoke(m.button === Qt.RightButton) }
        }
    }
    Loader {
        id: linuxTrayMenu
        active: false
        property real centerX: 0
        sourceComponent: TrayMenu {
            host: bar
            paletteRef: gp
            onFinished: Qt.callLater(linuxTrayMenu.unload)
        }
        function unload() { active = false }
        Connections {
            target: ActiveWindowBackend
            ignoreUnknownSignals: true
            function onTrayMenuReady(key, rows) {
                const app = bar.trayItems.find(entry => entry.id === key)
                if (!app || !bar.hasTray) return
                linuxTrayMenu.active = true
                linuxTrayMenu.item?.present(Object.assign({}, app, {menu: JSON.parse(rows)}), linuxTrayMenu.centerX)
            }
        }
    }
    Loader {
        id: trayFlyout
        active: false
        property real centerX: 0
        sourceComponent: Window {
            id: trayWin
            title: "PonieShell Tray"
            transientParent: null
            flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.NoDropShadowWindowHint
            color: "transparent"
            visible: true
            property bool opened: false
            property real t: opened ? 1 : 0
            Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(trayWin.opened ? 420 : 180); easing.type: Easing.BezierSpline; easing.bezierCurve: trayWin.opened ? Look.decel : Look.accel } }
            readonly property real pad: Look.trayPad
            width: panel.width + 2 * pad; height: panel.height + 2 * pad
            x: Math.round(bar.screenX + Math.max(0, Math.min(bar.screenW - width, trayFlyout.centerX - width / 2)))
            y: Math.round(bar.screenY + (bar.atBottom ? bar.screenH - bar.gap - bar.barH - height + pad - 8 : bar.gap + bar.barH + 8 - pad))
            function dismiss() {
                opened = false
                if (!t) Qt.callLater(unload)
            }
            function unload() { if (!opened && !t) trayFlyout.active = false }
            onTChanged: if (!opened && !t) Qt.callLater(unload)
            onActiveChanged: if (!active && opened) dismiss()
            onClosing: dismiss()
            Component.onCompleted: {
                opened = true
                Qt.callLater(function() { if (trayWin.opened) { trayWin.requestActivate(); panel.forceActiveFocus() } })
            }
            Item {
                id: panel
                x: trayWin.pad; y: trayWin.pad + (bar.atBottom ? 10 : -10) * (1 - trayWin.t)
                width: (empty.visible ? empty.implicitWidth : icons.width) + 16
                height: (empty.visible ? empty.implicitHeight : icons.height) + 16
                opacity: Math.min(1, trayWin.t * 1.6)
                transform: Scale {
                    origin.x: Look.golden ? Math.max(0, Math.min(panel.width, bar.screenX + trayFlyout.centerX - trayWin.x - panel.x)) : panel.width / 2
                    origin.y: bar.atBottom ? panel.height : 0
                    xScale: Look.glassSprings ? Look.popoverScale(trayWin.t, panel.width) : 0.86 + 0.14 * trayWin.t
                    yScale: Look.glassSprings ? xScale : 0.6 + 0.4 * trayWin.t
                }
                Keys.onEscapePressed: trayWin.dismiss()
                Shadow { anchors.fill: bg; radius: bg.radius; on: Look.shadows && Look.shadowPanels; size: Look.shadowSize * 0.8; strength: Look.shadowStrength }
                Rectangle { id: bg; ShellGlass { dark: !gp.light; materialRole: Look.golden ? "menu" : "regular" } anchors.fill: parent; radius: Look.sq ? 0 : Look.golden ? 24 : 14; color: gp.surface; border.width: Look.golden ? 0 : 1; border.color: gp.line }
                Text {
                    id: empty
                    anchors.centerIn: parent
                    visible: !bar.trayItems.length
                    text: Tr.t("No tray icons available")
                    color: gp.fg; font.family: Fonts.main; font.pixelSize: bar.traySize
                }
                Grid {
                    id: icons
                    x: 8; y: 8
                    columns: 5
                    Repeater { model: bar.trayItems; delegate: TrayButton { grid: true } }
                }
            }
        }
    }
    Component {
        id: mTray
        Row {
            readonly property bool shown: bar.hasTray
            height: bar.barH; spacing: 10
            Item {
                width: 24; height: bar.barH
                function toggle() {
                    if (trayFlyout.active) { trayFlyout.item?.dismiss(); return }
                    if (!bar.trayItems.length) ActiveWindowBackend.refreshTray(true)
                    trayFlyout.centerX = mapToItem(bar.contentItem, width / 2, 0).x
                    isl.closeCards()
                    popLoader.item?.popup?.close()
                    trayFlyout.active = true
                }
                Accessible.role: Accessible.Button
                Accessible.name: Tr.t("Tray")
                Accessible.onPressAction: toggle()
                HoverHandler { id: trayHover; enabled: Look.golden }
                Rectangle {
                    visible: Look.golden; anchors.centerIn: parent
                    width: parent.width + 8; height: parent.height - 6; radius: 12
                    color: bar.gpal.light ? "black" : "white"
                    opacity: trayFlyout.item?.opened ? 0.12 : trayHover.hovered ? 0.10 : 0
                }
                MIcon {
                    anchors.centerIn: parent; size: 20; name: "expand_more"; glyph: "\uf078"; color: bar.fg
                    rotation: bar.atBottom !== trayFlyout.active ? 180 : 0
                    Behavior on rotation { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140) } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: parent.toggle()
                }
            }
            Repeater {
                model: bar.pinnedTray
                delegate: TrayButton {}
            }
        }
    }

    Component {
        id: mVolume
        Item {
            property bool shown: true; width: 24; height: bar.barH
            MIcon {
                anchors.centerIn: parent; size: 22; color: bar.muted ? bar.dim : bar.fg
                name: bar.muted ? "volume_off" : (bar.vol < 0.34 ? "volume_mute" : (bar.vol < 0.67 ? "volume_down" : "volume_up"))
                glyph: String.fromCodePoint(bar.muted ? 0xF0581 : (bar.vol < 0.34 ? 0xF057F : (bar.vol < 0.67 ? 0xF0580 : 0xF057E)))
            }
            MouseArea {
                id: vm; objectName: "volumeMouse"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: function(m) {
                    if (m.button === Qt.RightButton) Vol.toggleMute()
                    else bar.showVolume(mapToItem(null, width / 2, 0).x)
                }
                onWheel: function(e) { Vol.nudge(null, Look.notches(e) * 0.04) }
            }
            HoverLine { on: !Look.golden && vm.containsMouse; full: 16 * Math.min(1, bar.vol); color: bar.fg }
        }
    }

    Component {
        id: mNetwork
        Item {
            property bool shown: true; width: 22; height: bar.barH
            Component.onCompleted: PowerBackend.refreshControls()
            readonly property bool connected: PowerBackend.controls.wifi === true
            MIcon { anchors.centerIn: parent; size: Look.golden && !parent.connected ? 15 : 18; color: parent.connected ? bar.fg : Look.golden ? Qt.alpha(bar.fg, 0.6) : bar.dim
                name: parent.connected ? "wifi" : "wifi_off"
                glyph: String.fromCodePoint(parent.connected ? 0xF05A9 : 0xF05AA) }
            MouseArea { id: nm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: function(m) { if (m.button === Qt.LeftButton) bar.showWireless("wifi", mapToItem(null, width / 2, 0).x); else Qt.openUrlExternally("ms-settings:network-wifi") } }
            HoverLine { on: !Look.golden && nm.containsMouse; color: bar.fg }
        }
    }

    Component {
        id: mBluetooth
        Item {
            property bool shown: true; width: 22; height: bar.barH
            Component.onCompleted: PowerBackend.refreshControls()
            readonly property bool connected: PowerBackend.controls.bluetooth === true
            MIcon { anchors.centerIn: parent; size: Look.golden && !parent.connected ? 15 : 18; color: parent.connected ? bar.fg : Look.golden ? Qt.alpha(bar.fg, 0.6) : bar.dim
                name: parent.connected ? "bluetooth" : "bluetooth_disabled"
                glyph: String.fromCodePoint(parent.connected ? 0xF00AF : 0xF00B2) }
            MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: function(m) { if (m.button === Qt.LeftButton) bar.showWireless("bluetooth", mapToItem(null, width / 2, 0).x); else Qt.openUrlExternally("ms-settings:bluetooth") } }
            HoverLine { on: !Look.golden && bm.containsMouse; color: bar.fg }
        }
    }

    Component {
        id: mBattery
        Item {
            readonly property bool shown: bar.hasBatt
            width: bt.implicitWidth + 4; height: bar.barH
            Row {
                id: bt; anchors.centerIn: parent; spacing: 5
                MIcon {
                    size: 16; anchors.verticalCenter: parent.verticalCenter
                    color: !bar.charging && bar.battPct <= (Look.golden ? 20 : 15) ? (Look.golden ? "#ff3b30" : "#ff6b6b") : bar.fg
                    name: bar.charging ? "battery_charging_full" : "battery_full"
                    glyph: String.fromCodePoint(bar.charging ? 0xF0084 : 0xF0079)
                }
                Text { anchors.verticalCenter: parent.verticalCenter; text: bar.battPct + "%"; color: bar.dim; font.family: Fonts.main; font.pixelSize: 12 }
            }
        }
    }

    Component { id: mNotify
        Item { property bool shown: true; width: 22; height: bar.barH
            MIcon { anchors.centerIn: parent; size: 18; color: nf.dnd ? bar.dim : bar.fg
                name: nf.dnd ? "notifications_off" : "notifications"
                glyph: String.fromCodePoint(nf.dnd ? 0xF009B : 0xF009A) }
            MouseArea { id: dm; objectName: "notificationMouse"; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                onClicked: function(m) {
                    if (m.button === Qt.RightButton) ConfigBackend.setDnd(!nf.dnd)
                    else bar.panel("notifications")
                } }
            HoverLine { on: !Look.golden && dm.containsMouse; color: bar.fg }
        }

    }

    Component {
        id: mIsland
        Item {
            id: ip
            property bool shown: true
            width: Math.round(isl.restW); height: bar.barH
            Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(Look.lite ? 180 : 300); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
            readonly property Item pillGroup: parent ? parent.pillGroup : null
            readonly property Item pillZone: parent ? parent.pillZone : null
            readonly property real inZone: parent ? x + parent.inZone : 0
            readonly property real bx: pillZone ? pillZone.x + inZone : 0
            Component.onCompleted: bar.islSlot = ip
            Component.onDestruction: if (bar.islSlot === ip) bar.islSlot = null
        }
    }

    Component { id: mViz
        Item { property bool shown: true; width: vz.implicitWidth + 8; height: bar.barH
            BarViz { id: vz; anchors.centerIn: parent; active: bar.on; style: Vibe.barStyle; size: Vibe.barSize
                thick: Math.round(bar.barH * (style === "liquid" ? 0.64 : 0.5))
                color: Look.golden || bar.goo || style !== "bars" ? gp.primary : bar.fg
                ink: gp.fg
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (Player.has) Player.toggle() }
        }
    }

    Component {
        id: mMusic
        Item {
            property bool shown: true; width: mu.width; height: bar.barH
            Rectangle {
                id: mu
                anchors.centerIn: parent
                readonly property bool playing: bar.player !== null
                width: playing ? 46 : 24; height: bar.barH - 12; radius: Look.sq ? 0 : (height / 2)
                Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                color: Look.golden ? "transparent" : playing ? (bar.goo ? gp.primary : Qt.rgba(1, 1, 1, mum.containsMouse ? 0.16 : 0.08))
                               : (mum.containsMouse ? Qt.rgba(1, 1, 1, 0.1) : "transparent")
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(200) } }
                scale: mum.pressed ? 0.92 : (mum.containsMouse ? 1.05 : 1)
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                readonly property color ic: !Look.golden && bar.goo && playing ? gp.inkPrimary : bar.fg
                Row {
                    anchors.centerIn: parent; spacing: 3
                    MIcon { anchors.verticalCenter: parent.verticalCenter; size: 16; name: "music_note"; glyph: String.fromCodePoint(0xF075A); color: mu.ic }
                    Row {
                        visible: mu.playing; anchors.verticalCenter: parent.verticalCenter; spacing: 2; height: 12
                        Repeater {
                            model: mu.playing ? 3 : 0
                            Rectangle {
                                width: 3; radius: Look.sq ? 0 : 1.5; anchors.bottom: parent.bottom; color: mu.ic
                                property real h: 4
                                height: h
                                SequentialAnimation on h {
                                    running: mu.playing && !Look.lite && Look.motionEnabled; loops: Animation.Infinite
                                    NumberAnimation { to: 12; duration: 280 + index * 80; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 3; duration: 320 + index * 60; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }
                }
            }
            MouseArea { id: mum; objectName: "musicMouse"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); bar.popAt(parent, "music") } }
        }
    }

    Component {
        id: mPower
        Item {
            property bool shown: true; width: 22; height: bar.barH
            MIcon {
                anchors.centerIn: parent; name: "power_settings_new"; glyph: String.fromCodePoint(0xF0425); size: 18
                color: Look.golden ? bar.fg : pm.containsMouse ? "#ff6b6b" : bar.dim
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(150) } }
            }
            MouseArea {
                id: pm; objectName: "powerMouse"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { Sfx.play("click"); bar.panel("power", pm.mapToItem(null, pm.width / 2, 0).x) }
            }
            HoverLine { on: !Look.golden && pm.containsMouse; color: "#ff6b6b" }
        }
    }

    readonly property bool islandNotifs: hasIsland && shownBar && islSlot !== null && lay.center.indexOf("island") >= 0
        && bc.island_dynamic !== false && bc.island_notifs !== false
    property bool widgetStats: false
    PanelLoader { id: volumeMenu }
    PanelLoader { id: wifiMenu }
    PanelLoader { id: bluetoothMenu }
    function showWireless(key, cx, cy, dockSpace) {
        const menu = key === "wifi" ? wifiMenu.request("WifiMenu.qml") : bluetoothMenu.request("BluetoothMenu.qml")
        if (!menu) return
        menu.cx = cx
        menu.cy = cy ?? -1
        menu.dockSpace = dockSpace ?? -1
        menu.open = !menu.open
    }
    function openToday() { isl.openInfo(Look.golden && vertical ? (bc.island_tab || "today") : "today", true) }
    function showVolume(cx, cy, dockSpace) {
        const menu = volumeMenu.request("VolumeMenu.qml")
        if (!menu) return
        if (menu.open) { menu.open = false; return }
        menu.cx = cx
        menu.cy = cy ?? -1
        menu.dockSpace = dockSpace ?? -1
        menu.open = true
    }
    // Explorer keeps Win+N when the Windows listener cannot read history.
    readonly property bool desktopHistory: nf.shellMode && NotificationBackend.available === true
        && /^(Meta|Win)\+N$/i.test(ConfigBackend.windowsOverrides?.shortcuts?.notifications ?? "")
    function desktopCommand(command) {
        if (command === 1) panel("launcher")
        else if (command === 2 || command === 3) nf.showSection(command === 3)
        else if (command === 4) panel("gaming")
        else if (command === 5) {
            const menu = deskPanel.request("DeskMenu.qml")
            if (menu) menu.present(ConfigBackend.cursorPosition())
        }
        else if (command === 6) panel("record")
        else if (command === 7) ConfigBackend.runAction("snip_full")
    }
    readonly property int notifCount: nf.count
    Timer { id: delayedRecord; interval: 450; onTriggered: if (!ConfigBackend.recording) ConfigBackend.toggleRecord() }
    function panel(name, cx, cy, dockSpace) {
        if (name === "record") {
            if (ConfigBackend.finalizing) return
            if (ConfigBackend.recording) ConfigBackend.toggleRecord()
            else if (delayedRecord.running) delayedRecord.stop()
            else delayedRecord.start()
            return
        }
        if (name === "gaming") {
            const game = gamePanel.request("GamePanel.qml")
            if (game) game.open = !game.open
            return
        }
        if (name === "wallpaper") {
            if (!ConfigBackend.wallpapers?.pickerEnabled) return
            const picker = wallpaperPanel.request("WallPicker.qml")
            if (picker) picker.open = !picker.open
            return
        }
        if (name === "notifications") {
            nf.history = !nf.history
            return
        }
        const loader = name === "power" ? powerPanel : launcherPanel
        const panel = loader.request(name === "power" ? "PowerMenu.qml" : "Launcher.qml")
        if (!panel) return
        if (panel.open) { panel.closePanel(); return }
        if (name === "power") {
            panel.cy = cy ?? -1
            panel.dockSpace = dockSpace ?? -1
            panel.openPanel(cx ?? bar.screenW - 120)
        }
        else panel.openPanel()
    }
    // LazyPanel.qml and shell.qml @ f311fd2. Restart on each command,
    // including toggles. Never unload during a closing animation.
    component PanelLoader: Loader {
        id: panelLoader
        property int keep: 120000
        active: false
        function request(file) {
            if (!item) {
                setSource(file, {host: bar})
                active = true
                if (!item) { active = false; return null }
            }
            idle.restart()
            return item
        }
        Timer {
            id: idle
            interval: panelLoader.keep; repeat: true
            onTriggered: if (!panelLoader.item?.open && !panelLoader.item?.visible) {
                stop()
                panelLoader.active = false
            }
        }
    }
    PanelLoader { id: launcherPanel; keep: 600000 }
    PanelLoader { id: wallpaperPanel }
    PanelLoader { id: gamePanel }
    PanelLoader { id: recCard }
    PanelLoader { id: deskPanel }
    Rectangle {
        visible: bar.recOn && isl.ghost
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 9; height: 9; radius: 5; color: "#e5484d"; z: 100
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (bar.recOn) ConfigBackend.toggleRecord() }
    }
    PanelLoader { id: powerPanel }
    Notifs {
        id: nf
        host: bar
        islandEdge: bar.islandNotifs ? (bar.atBottom ? "bottom" : "top") : ""
    }
    readonly property var notifications: nf
    readonly property var wx: StatsBackend.weather.forecast ?? null
    readonly property var st: StatsBackend.stats.bar
    readonly property bool popOpen: popLoader.item?.popup?.open ?? false
    Binding {
        target: StatsBackend
        property: "active"
        value: bar.widgetStats || nf.overviewActive || (ConfigBackend.desktopConfig.dock.enabled === true &&
            (ConfigBackend.desktopConfig.dock.mods || []).includes("sysmon")) || ((bar.on || bar.ghostOnly) && (bar.laid(bar.lay, "sysmon") ||
            (bar.popOpen && popLoader.item.popup.kind === "system"))) ||
            (isl.cardWant === "info" && isl.infoTab === "system")
    }
    Timer {
        interval: 1800000
        running: (bar.on || bar.ghostOnly) && (bar.laid(bar.lay, "weather") || bar.popOpen)
        repeat: true; triggeredOnStart: true
        onTriggered: StatsBackend.refreshWx(true)
    }
    Connections {
        target: ConfigBackend
        function onPanelRequested(action) { bar.panel(action) }
        function onRecordCard(file) {
            const card = recCard.request("RecCard.qml")
            if (card) card.present(file)
        }
        function onRecordingChanged() {
            if (ConfigBackend.recording && recCard.item) recCard.item.open = false
        }
        function onPanelCommand(name, line) {
            const parts = line.split(" ")
            const arg = parts[1]
            if (name === "launcher-open") bar.panel("launcher")
            if (name === "cc-open") nf.history = arg === "open" ? true : (arg === "close" ? false : !nf.history)
            if (name === "power-open") {
                // PowerMenu.qml:62-68, f311fd2. The second argument is a
                // vertical bar's y coordinate or the space above a bottom Dock.
                const x = parseFloat(arg), y2 = parts[2] || "", y = parseFloat(y2)
                const dockSpace = y2.indexOf("dock:") === 0 ? (parseFloat(y2.substring(5)) || 80) : -1
                bar.panel("power", isNaN(x) ? bar.screenW - 120 : x, isNaN(y) ? -1 : y, dockSpace)
            }
        }
        function onWeatherChanged() {
            if (bar.laid(bar.lay, "weather") || bar.popOpen) StatsBackend.refreshWx(true)
            if (isl.infoOpen || bar.bc.island_weather !== false) StatsBackend.refreshWx(false)
        }
        function onBarPopup(line) {
            const parts = line.split(" ")
            const kind = parts[1] || "calendar"
            if (["calendar", "weather", "system", "music"].indexOf(kind) < 0) return
            popLoader.active = true
            popLoader.item.popup.toggle(kind, parts[2] !== undefined ? parseFloat(parts[2]) : 200)
        }
    }
    function popAt(it, kind) {
        const pos = it.mapToItem(body, it.width / 2, 0)
        popLoader.active = true
        const card = popLoader.item.popup
        card.fromW = it.width + 16
        card.toggle(kind, pos.x)
    }
    Loader {
        id: popLoader
        active: false
        sourceComponent: Window {
            id: popWin
            readonly property alias popup: cardLoader.item
            readonly property real pad: Math.max(Look.shadowSize, bar.barH + 8)
            color: "transparent"
            flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
            visible: popup !== null
            width: Math.ceil((popup?.width ?? 0) + 2 * pad)
            height: Math.ceil((popup?.height ?? 0) + 2 * pad)
            x: Math.round(bar.screenX + bar.gap + (popup?.x ?? 0) - pad)
            y: Math.round(bar.atBottom ? bar.screenY + bar.screenH - bar.gap - bar.barH - 8 - (popup?.height ?? 0) - pad
                                       : bar.screenY + bar.gap + bar.barH + 8 - pad)
            function activatePopup() {
                if (popup?.open) { requestActivate(); popup.forceActiveFocus() }
            }
            Component.onCompleted: Qt.callLater(activatePopup)
            onActiveChanged: if (!active && popup) popup.close()
            onClosing: Qt.callLater(popWin.unloadClosedWindow)
            function unloadClosedWindow() { if (!visible) popLoader.active = false }
            Loader {
                id: cardLoader
                focus: true
                Keys.onEscapePressed: popWin.popup.close()
                transform: Translate { x: popWin.pad - (popWin.popup?.x ?? 0); y: popWin.pad }
                source: "BarPop.qml"
                onLoaded: {
                    item.pal = gp
                    item.down = Qt.binding(() => !bar.atBottom)
                    item.areaW = Qt.binding(() => body.width)
                    item.wx = Qt.binding(() => bar.wx)
                    item.st = Qt.binding(() => bar.st)
                    item.barH = Qt.binding(() => bar.barH)
                }
            }
            Connections {
                target: popWin.popup
                function onOpenChanged() {
                    if (popWin.popup.open) isl.closeCards()
                    else Qt.callLater(popWin.unload)
                }
                function onTChanged() { if (!popWin.popup.open && popWin.popup.t === 0) Qt.callLater(popWin.unload) }
            }
            function unload() { if (popup && !popup.open && popup.t === 0) popLoader.active = false }
        }
    }

    Component { id: mWeather
        Item { property bool shown: true; width: wr.implicitWidth + 4; height: bar.barH
            Row { id: wr; anchors.centerIn: parent; spacing: 5
                WxIcon { anchors.verticalCenter: parent.verticalCenter; size: 17; cond: bar.wx ? bar.wx.cond : ""; color: bar.goo ? gp.primary : bar.fg
                    night: { const h = bar.now.getHours(); return h < 6 || h >= 19 } }
                Text { anchors.verticalCenter: parent.verticalCenter; text: bar.wx ? bar.wx.temp + "°" : "--"; color: bar.fg; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
            }
            MouseArea { id: wm2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); bar.popAt(parent, "weather") } }
            HoverLine { on: !Look.golden && wm2.containsMouse; color: bar.fg }
        }
    }
    // Bar.qml V6.60. Keep advancing an active session even if its module
    // is removed, so a hidden work timer cannot leave DND enabled forever.
    readonly property var fc: ConfigBackend.focusTimer.state
    property real fcNow: Date.now() / 1000
    readonly property real fcLeft: fc.phase === "idle" ? 0 : (fc.paused ? (fc.left || 0) : Math.max(0, (fc.end || 0) - fcNow))
    Timer {
        interval: 1000; repeat: true; running: bar.fc.phase !== "idle" && !bar.fc.paused
        onTriggered: {
            bar.fcNow = Date.now() / 1000
            if (bar.fcLeft <= 0) ConfigBackend.focusTimer.command("next")
        }
    }
    Connections {
        target: ConfigBackend.focusTimer
        function onChanged() { bar.fcNow = Date.now() / 1000 }
        function onNotify(title, body) {
            nf.arrive({appName: "Focus", summary: title, body: body, urgency: 1, expireTimeout: 0})
        }
    }
    function fcText(sec) { const m = Math.floor(sec / 60), x = Math.floor(sec % 60); return m + ":" + (x < 10 ? "0" : "") + x }
    Component { id: mFocus
        Item {
            id: fm
            property bool shown: true
            readonly property bool on: bar.fc.phase !== "idle"
            readonly property bool brk: bar.fc.phase === "break"
            readonly property real frac: on && bar.fc.len > 0 ? Math.max(0, Math.min(1, 1 - bar.fcLeft / bar.fc.len)) : 0
            readonly property color tint: brk ? Qt.tint(gp.primary, Qt.rgba(1, 0.75, 0.45, 0.45)) : (bar.goo ? gp.primary : bar.fg)
            width: fr.width + (on ? 14 : 6); height: bar.barH
            Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.2 } }
            // a soft pill while it runs
            Rectangle {
                anchors.centerIn: parent; width: parent.width; height: Math.min(bar.barH - 8, 28); radius: Look.sq ? 0 : height / 2
                color: Qt.rgba(fm.tint.r, fm.tint.g, fm.tint.b, fm.on ? (fma.containsMouse ? 0.24 : 0.16) : (fma.containsMouse ? 0.1 : 0))
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(200) } }
            }
            Row {
                id: fr
                anchors.centerIn: parent; spacing: 6
                Item {
                    width: 20; height: 20; anchors.verticalCenter: parent.verticalCenter
                    Canvas {
                        anchors.fill: parent; visible: fm.on
                        readonly property real v: fm.frac
                        readonly property color c: fm.tint
                        onVChanged: requestPaint(); onCChanged: requestPaint(); onVisibleChanged: requestPaint()
                        onPaint: {
                            const g = getContext("2d"); g.reset(); g.lineWidth = 2.2; g.lineCap = "round"
                            g.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.25); g.beginPath(); g.arc(10, 10, 8.5, 0, Math.PI * 2); g.stroke()
                            if (v > 0.003) { g.strokeStyle = c; g.beginPath(); g.arc(10, 10, 8.5, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * v); g.stroke() }
                        }
                    }
                    MIcon { anchors.centerIn: parent; size: fm.on ? 11 : 18; filled: fm.on
                        name: fm.brk ? "coffee" : (bar.fc.paused ? "pause" : (fm.on ? "bolt" : "timer"))
                        glyph: String.fromCodePoint(fm.brk ? 0xF0176 : 0xF13AB); color: fm.on ? fm.tint : bar.dim }
                }
                Text {
                    visible: fm.on; anchors.verticalCenter: parent.verticalCenter
                    text: bar.fcText(bar.fcLeft)
                    font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                    color: fm.tint; opacity: bar.fc.paused ? 0.6 : 1
                    SequentialAnimation on opacity { running: Look.motionEnabled && bar.fc.paused === true; loops: Animation.Infinite
                        NumberAnimation { to: 0.3; duration: 700 } NumberAnimation { to: 0.8; duration: 700 } }
                }
            }
            MouseArea {
                id: fma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: function(e) {
                    Sfx.play("click")
                    ConfigBackend.focusTimer.command((e.button === Qt.LeftButton ? "toggle" : (e.button === Qt.MiddleButton ? "skip" : "stop")))
                    bar.fcNow = Date.now() / 1000
                }
            }
        }
    }
    Component { id: mSysmon
        Item { property bool shown: true; width: sr.implicitWidth + 4; height: bar.barH
            Row { id: sr; anchors.centerIn: parent; spacing: 6
                Repeater {
                    // a fixed model: the rings stay and only their value moves (a model built from the numbers made
                    // all three again at every reading, so they blinked out every few seconds)
                    model: [["memory", 0xF035B, "cpu"], ["memory_alt", 0xF061A, "ram"], ["hard_drive", 0xF02CA, "disk"]]
                    delegate: Item {
                        width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter
                        // the use, gliding to each new reading
                        property real use: Math.max(0, Math.min(100, bar.st[modelData[2]] || 0)) / 100
                        Behavior on use { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(900); easing.type: Easing.OutCubic } }
                        // a ring that fills with the use
                        Canvas {
                            anchors.fill: parent
                            readonly property real v: parent.use
                            readonly property color c: bar.goo ? gp.primary : bar.fg
                            onVChanged: requestPaint(); onCChanged: requestPaint()
                            onPaint: {
                                const g = getContext("2d"); g.reset(); g.lineWidth = 2.4; g.lineCap = "round"
                                g.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.22); g.beginPath(); g.arc(12, 12, 10, 0, Math.PI * 2); g.stroke()
                                if (v > 0.005) { g.strokeStyle = c; g.beginPath(); g.arc(12, 12, 10, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.min(1, v)); g.stroke() }
                            }
                        }
                        MIcon { anchors.centerIn: parent; size: 11; name: modelData[0]; glyph: String.fromCodePoint(modelData[1]); color: bar.fg }
                    }
                }
            }
            MouseArea { id: sm2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); bar.popAt(parent, "system") } }
            HoverLine { on: !Look.golden && sm2.containsMouse; color: bar.fg }
        }
    }

    function wsTint(id) { return gpal.primary }

    // ---------- Zone & Pill Groups (exact Bar.qml:794-871) ----------
    component Zone: Row {
        id: zone
        required property string side
        property var mods: []
        // Style overrides are visual only. Dynamic must recover the stored grouping verbatim.
        readonly property var savedGroups: Look.golden && (bar.sty === "islands" || bar.sty === "pills")
            ? undefined : ((bar.bc.layout || {}).groups || {})[side]
        readonly property bool custom: Array.isArray(savedGroups)
        readonly property var groups: BarGroups.partition(mods, savedGroups, bar.sty === "pills")
        readonly property bool any: width > 0
        readonly property var pillItems: {
            const out = []
            for (let i = 0; i < children.length; i++) {
                const c = children[i]
                if (c && c.pillBackground && c.visible) out.push(c)
            }
            return out
        }
        height: bar.barH
        spacing: 8

        Repeater {
            model: zone.groups
            delegate: Rectangle {
                id: group
                required property var modelData
                readonly property var mods: modelData
                readonly property bool legacyPill: bar.sty === "pills" && !zone.custom
                readonly property bool onlyIsland: mods.length === 1 && mods[0] === "island"
                readonly property bool pillBackground: (zone.custom || body.soft || legacyPill) && !onlyIsland && !(Look.golden && bar.sty === "flat")
                readonly property real gap: legacyPill ? 0 : (bar.goo ? 2 : 14)
                readonly property real inset: !pillBackground || legacyPill ? 0 : (bar.goo ? 12 : 28)
                width: row.width > 0 ? Math.max(0, row.width - gap) + inset : 0
                height: bar.hug ? bar.barH - 8 : bar.barH
                y: bar.hug ? 4 : 0
                visible: width > 0
                radius: Look.sq ? 0 : height / 2
                color: pillGlass.painted || !pillBackground || bar.oneSurface ? "transparent" : bar.hug ? body.hpill
                    : zone.custom && (bar.sty === "flat" || bar.sty === "island" || bar.notch)
                    ? Qt.lighter(bar.bg, 2.7) : bar.bg
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(300) } }
                border.width: !pillGlass.painted && pillBackground ? 1 : 0
                border.color: bar.line
                ShellGlass { id: pillGlass; materialRole: liveGlass ? "dock" : "regular"; opacity: bar.lensOpacity; dark: !gp.light; replaceBase: false; fineEdges: true; on: Look.liquid && group.pillBackground && !bar.card && !bar.framed && bar.sty !== "island" && bar.sty !== "flat" }
                Frame { visible: Look.sq && Look.frameIn > 0 && group.pillBackground && !bar.hug }

                Row {
                    id: row
                    x: Math.round((parent.width - width) / 2)
                    y: Math.round((parent.height - height) / 2)
                    Repeater {
                        model: group.mods
                        delegate: Item {
                            id: slot
                            readonly property bool shown: ld.status === Loader.Ready && ld.item && ld.item.shown !== false
                            readonly property bool hoverable: bar.goo && modelData !== "launcher" && modelData !== "island"
                            property bool born: !Look.motionEnabled
                            Timer { running: !slot.born; interval: 40 + index * 45; onTriggered: slot.born = true }
                            property real k: born && shown ? 1 : 0
                            Behavior on k { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(slot.k < 0.5 ? 320 : 220); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
                            readonly property real full: ld.width + (group.legacyPill ? 24 : 0) + (hoverable ? 16 : (bar.goo ? 4 : 0))
                            visible: k > 0.01
                            width: (full + group.gap) * k
                            height: bar.barH
                            clip: k < 0.995
                            opacity: Math.min(1, k * 1.4)
                            scale: 0.7 + 0.3 * k
                            readonly property bool highlighted: Look.golden && bar.menuOpen(modelData)
                            HoverHandler { id: sh; enabled: Look.golden ? bar.menuHover(modelData) : slot.hoverable }
                            Rectangle {
                                visible: sh.enabled || slot.highlighted; anchors.centerIn: parent
                                width: Look.golden ? Math.min(slot.width, ld.width + 8) : slot.full
                                height: bar.barH - (Look.golden ? 6 : 8)
                                radius: Look.golden ? 12 : Look.sq ? 0 : height / 2
                                color: Look.golden ? (bar.gpal.light ? "black" : "white") : bar.fg
                                opacity: slot.highlighted ? 0.12 : sh.hovered ? 0.10 : 0
                                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160) } }
                            }
                            Loader {
                                id: ld
                                readonly property Item pillGroup: group
                                readonly property Item pillZone: zone
                                readonly property real inZone: group.x + row.x + slot.x + x
                                anchors.centerIn: parent
                                sourceComponent: bar.compFor(modelData)
                            }
                        }
                    }
                }
            }
        }
    }

    // ---------- The bar body (exact Bar.qml:874-1037) ----------
    Item {
        id: body
        x: bar.gap
        y: bar.atBottom ? bar.height - bar.barH - bar.gap : bar.gap
        width: parent.width - 2 * bar.gap
        height: bar.barH
        opacity: (bar.shownBar ? 1 : 0) * (1 - bar.swap)
        Behavior on opacity { enabled: Look.motionEnabled && !styAnim.running; NumberAnimation { duration: Look.motionDuration(240) } }
        transform: [
            Scale { origin.x: body.width / 2; origin.y: bar.atBottom ? body.height : 0; xScale: 1 - 0.035 * bar.swap; yScale: 1 - 0.2 * bar.swap },
            Translate { y: (bar.atBottom ? 8 : -8) * bar.swap },
            Translate {
                y: !bar.on && !bar.ghostOnly ? (bar.atBottom ? 12 : -12) : (bar.shownBar ? 0 : (bar.atBottom ? 1 : -1) * (bar.barH + bar.gap * 2 + 4))
                Behavior on y { enabled: Look.motionEnabled; NumberAnimation { id: slideBar; onRunningChanged: Qt.callLater(bar.syncInput); duration: Look.motionDuration(360); easing.type: bar.shownBar ? (Look.liquid ? Easing.OutCubic : Easing.OutBack) : Easing.InCubic; easing.overshoot: 0.8 } }
            }
        ]

        // island / flat / frame / floating single background
        Rectangle {
            id: bodyBg
            ShellGlass { id: barLens; materialRole: liveGlass ? "dock" : "regular"; opacity: bar.lensOpacity; sampleInk: true; dark: !gp.light }
            Frame { }
            anchors.fill: parent
            visible: (bar.sty === "island" || bar.sty === "flat" || bar.framed || bar.card) && bar.barK > 0.01
            opacity: bar.barK
            radius: Look.sq ? 0 : (bar.sty === "island" ? height / 2 : (bar.card ? 18 : 0))
            color: bar.framed || bar.card ? body.frameFill : bar.bg
            border.width: bar.sty === "island" || bar.card ? 1 : 0
            border.color: bar.line
            Rectangle {
                visible: bar.sty === "flat"; width: parent.width; height: 1; color: bar.line
                anchors.bottom: bar.atBottom ? undefined : parent.bottom
                anchors.top: bar.atBottom ? parent.top : undefined
            }
        }

        readonly property bool soft: bar.sty === "islands" || bar.goo
        readonly property var pillItems: zl.pillItems.concat(zc.pillItems, zr.pillItems)
        readonly property real edge: bar.sty === "island" ? 16 : (bar.sty === "flat" ? 14 : (bar.framed || bar.card ? 8 : 0))
        readonly property color frameFill: Look.sq ? bar.gpal.minSurface : Qt.rgba(body.hbase.r, body.hbase.g, body.hbase.b, Look.golden ? bar.lensOpacity : Look.flat ? 1 : Math.min(1, bar.alpha + 0.12))

        // notch geometry
        readonly property real ngap: 22
        readonly property real nW: (zl.any ? zl.width : 0) + (zc.any ? zc.width : 0) + (zr.any ? zr.width : 0)
            + ngap * Math.max(0, (zl.any ? 1 : 0) + (zc.any ? 1 : 0) + (zr.any ? 1 : 0) - 1)
        readonly property string islZone: !bar.notch || !bar.islSlot ? ""
            : ((bar.lay.left || []).indexOf("island") >= 0 ? "left" : ((bar.lay.center || []).indexOf("island") >= 0 ? "center"
            : ((bar.lay.right || []).indexOf("island") >= 0 ? "right" : "")))
        readonly property real islRel: islZone === "" ? -1
            : (islZone === "left" ? 0 : (islZone === "center" ? (zl.any ? zl.width + ngap : 0) : nW - zr.width)) + bar.islSlot.inZone + bar.islSlot.width / 2
        readonly property bool islMid: islRel >= 0
        readonly property real nX: islMid ? Math.round(width / 2 - islRel) : Math.round((width - nW) / 2)
        readonly property real nHalf: islMid ? Math.max(islRel, nW - islRel) : nW / 2

        // Pill shadows
        Repeater {
            model: {
                if (!bar.shadowOn || bar.hug || bar.framed) return []
                if (bar.sty === "island" || bar.card) return [body]
                return body.pillItems
            }
            delegate: Item {
                readonly property var src: modelData
                readonly property point pos: {
                    let px = 0, py = 0
                    for (let item = src; item && item !== body; item = item.parent) { px += item.x; py += item.y }
                    return Qt.point(px, py)
                }
                visible: src && src.visible !== false && src.width > 0 && src.onlyIsland !== true && bar.barK > 0.01
                opacity: bar.barK * (Look.golden ? bar.lensOpacity : 1)
                x: pos.x; y: pos.y + 3
                width: src ? src.width : 0; height: bar.barH
                Rectangle { anchors.fill: parent; anchors.margins: -1; radius: Look.sq ? 0 : (bar.card && src === body ? 19 : height / 2); color: Qt.rgba(0, 0, 0, 0.18) }
                Rectangle { anchors.fill: parent; anchors.margins: -3; radius: Look.sq ? 0 : (bar.card && src === body ? 21 : height / 2); color: Qt.rgba(0, 0, 0, 0.08) }
            }
        }

        readonly property color notchFill: Look.golden ? bar.gpal.surface : Look.sq ? gp.minSurface : Qt.rgba(0.02, 0.02, 0.025, Look.flat ? 1 : bar.alpha)

        // Notch background (lazy-loaded: 0 MB Canvas RAM when not in notch style)
        Loader {
            id: notchBgLoader
            active: bar.notch && bar.barK > 0.01
            readonly property real ear: 14
            width: Math.round(2 * body.nHalf) + 2 * ear + 40
            height: bar.barH + bar.gap
            x: Math.round(body.width / 2 - body.nHalf) - ear - 20
            y: bar.atBottom ? 0 : -bar.gap
            sourceComponent: NotchShape {
                opacity: bar.barK
                flip: bar.atBottom
                fill: body.notchFill
                shadow: bar.shadowOn
            }
        }

        // Edge (hug) shapes (lazy-loaded: 0 MB Canvas RAM when not in edge style)
        readonly property real hpad: 7
        readonly property color hbase: Look.sq ? bar.gpal.minSurface : Qt.darker(bar.gpal.surface, 1.35)
        readonly property color hfill: Qt.rgba(hbase.r, hbase.g, hbase.b, Look.golden ? bar.lensOpacity : Look.flat ? 1 : Math.min(1, bar.alpha + 0.1))
        readonly property color hcard: Qt.lighter(gp.card, 1.12)
        readonly property color hpill: Qt.rgba(hcard.r, hcard.g, hcard.b, Look.flat ? 1 : Math.min(1, bar.alpha + (bar.hugFrame ? 0.16 : 0.1)))
        function spanOf(z) {
            let a = z.x, b = z.x + z.width
            if (bar.islSlot && isl.visible && !isl.ghost && z.mods.indexOf("island") >= 0) {
                a = Math.min(a, isl.x); b = Math.max(b, isl.x + isl.width)
            }
            return [a, b]
        }
        component Hug: Loader {
            id: hg
            property Item zn
            property bool openL: false
            property bool openR: false
            readonly property real ear: 16
            readonly property var sp: body.spanOf(zn)
            active: bar.hugFrame && zn.any && bar.barK > 0.01
            height: bar.barH + bar.gap
            y: bar.atBottom ? 0 : -bar.gap
            sourceComponent: HugShape {
                opacity: bar.barK
                flip: bar.atBottom
                openL: hg.openL
                openR: hg.openR
                fill: body.hfill
                shadow: bar.shadowOn
            }
        }
        Hug { id: hl; zn: zl; openL: true; x: -bar.gap; width: Math.round(sp[1] + body.hpad + ear + bar.gap) }
        Hug { id: hc; zn: zc; x: Math.round(sp[0] - body.hpad - ear); width: Math.round(sp[1] - sp[0] + 2 * (body.hpad + ear)) }
        Hug { id: hr; zn: zr; openR: true; x: Math.round(sp[0] - body.hpad - ear); width: body.width - x + bar.gap }

        Zone { id: zl; side: "left"; mods: bar.lay.left || []; opacity: bar.barK; visible: bar.barK > 0.01
            x: bar.notch ? body.nX : (bar.hug ? 8 : body.edge) }
        Zone { id: zc; side: "center"; mods: bar.lay.center || []; opacity: bar.barK; visible: bar.barK > 0.01
            x: Math.round(bar.notch ? body.nX + (zl.any ? zl.width + body.ngap : 0) : (body.width - width) / 2) }
        Zone { id: zr; side: "right"; mods: bar.lay.right || []; opacity: bar.barK; visible: bar.barK > 0.01
            x: bar.notch ? body.nX + body.nW - width : body.width - width - (bar.hug ? 8 : body.edge) }

        // Dynamic Island centered on its slot
        DynIsland {
            id: isl
            objectName: "isl"
            nf: bar.notifications
            onInfoOpenChanged: {
                if (infoOpen) {
                    if (bar.popOpen) popLoader.item.popup.close()
                    StatsBackend.refreshWx(false)
                }
            }
            visible: bar.on || bar.ghostOnly
            ghost: !bar.on || !(bar.hasIsland && bar.islSlot !== null)
            bar: bar
            pal: gp
            areaW: body.width
            readonly property Item part: bar.islSlot ? bar.islSlot.pillZone : null
            readonly property Item pillGroup: bar.islSlot ? bar.islSlot.pillGroup : null
            readonly property bool inNotch: bar.notch && !(part && part.custom)
            fill: inNotch ? body.notchFill : (bar.hug ? body.hpill : (bar.goo ? gp.surface : Qt.rgba(bar.bg.r, bar.bg.g, bar.bg.b, Math.min(1, bar.alpha + 0.14))))
            flatRest: bar.oneSurface || inNotch || !(pillGroup && pillGroup.onlyIsland)
            readonly property real cx: bar.islSlot ? bar.islSlot.bx + bar.islSlot.width / 2 : body.width / 2
            x: Math.round(Math.max(0, Math.min(body.width - width, cx - width / 2)))
            y: bar.atBottom ? bar.barH - height : 0
            partMid: part && pillGroup && !ghost
                ? (bar.notch ? body.width / 2 : bar.hug && !part.custom ? Math.round((body.spanOf(part)[0] + body.spanOf(part)[1]) / 2)
                    : Math.round(part.x + pillGroup.x + pillGroup.width / 2)) : -1
        }
    }
}
