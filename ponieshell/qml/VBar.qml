import PonieShell.Backend 1.0
import QtQuick
import "BarGroups.js" as BarGroups

// The DarkShadow bar on the LEFT or RIGHT edge (Settings > DarkShadow bar > Position). The same modules as the
// top bar, stacked: the layout's left zone goes on top, center in the middle, right at the bottom. The clock
// stands as hours over minutes (a click opens the island's Today card at the top of the screen, Bar.qml keeps the
// island there), the workspaces as a column of dots, the visualizer grows sideways. The styles of the top bar
// and the launcher's logo work here too; the menus open beside the bar,
// level with their icon, and the bar slides in and out when it moves.
// (The top / bottom bar is Bar.qml; only one of the two shows.)
Window {
    id: vb
    objectName: "VBar"
    property var host
    readonly property var bc: host.bc
    transientParent: null
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool | Qt.WindowDoesNotAcceptFocus
    x: host.screenX + (atRight ? host.screenW - width : 0)
    y: host.screenY
    height: host.screenH
    // Keep a narrow hit strip after sliding off screen, as on the top bar.
    readonly property bool hideOn: Look.golden && bc.autohide === true
    property bool peek: false
    readonly property bool concealed: hideOn && !peek
    // At fractional DPI Win32 rounds origin and width independently. Grow inward
    // by one logical pixel only when that fixes the rounded right edge.
    readonly property real dpr: Screen.devicePixelRatio
    function edgeError(w) {
        return Math.abs(Math.round((host.screenW - w) * dpr) + Math.round(w * dpr) - Math.round(host.screenW * dpr))
    }
    readonly property int backingWidth: atRight && edgeError(reservedDepth + 1) < edgeError(reservedDepth)
        ? reservedDepth + 1 : reservedDepth
    width: concealed && !hideMotion.running ? 3 : backingWidth
    Timer { id: leaveT; interval: 700; onTriggered: vb.peek = false }
    HoverHandler {
        enabled: vb.hideOn
        onHoveredChanged: {
            if (hovered) { leaveT.stop(); vb.peek = true }
            else leaveT.restart()
        }
    }
    onHideOnChanged: { peek = false; Qt.callLater(reserve) }
    function reserve() { AppBarBackend.reserveWindow("vertical", vb, atRight ? "right" : "left", on && !hideOn ? reservedDepth : 0) }
    onAtRightChanged: Qt.callLater(reserve)
    onReservedDepthChanged: Qt.callLater(reserve)
    Component.onCompleted: {
        atRight = wantRight
        sty = want
        t = on ? 1 : 0
        reserve()
    }
    // the edge it sits on now. A move to the other edge (or a new style) plays out: it slides away, changes, slides back
    readonly property bool wantRight: bc.position === "right"
    property bool atRight: false
    readonly property bool on: bc.enabled !== false && (bc.position === "left" || bc.position === "right")
    // Use Bar's normalized style on all four edges.
    readonly property string want: host.want
    property string sty: "dynamic"
    readonly property bool framed: sty === "frame"
    readonly property bool card: sty === "floating"
    readonly property bool hug: sty === "edge"
    readonly property bool notch: sty === "notch"
    readonly property bool goo: sty === "dynamic" || framed || card || hug
    readonly property bool singlePanel: flat || framed || card || sty === "island"
    readonly property bool showFrame: on && framed && !concealed && t > 0.5
    readonly property bool flat: sty === "flat"
    readonly property bool zoned: sty === "islands" || sty === "dynamic"
    readonly property bool pills: sty === "pills"
    readonly property int barW: bc.height ? bc.height + 4 : 42
    readonly property real gap: flat || framed ? 0 : hug ? 3 : 8
    readonly property real windowGap: Number.isFinite(bc.window_gap) ? Math.max(0, Math.min(24, bc.window_gap)) : gap
    readonly property real reservedDepth: barW + gap + windowGap
    readonly property real lensOpacity: host.lensOpacity
    readonly property real alpha: Look.flat ? 1 : (bc.opacity !== undefined ? bc.opacity : 0.72)
    NPal {
        id: gp
        theme: "shell"
        backgroundTone: Look.golden && (barLens.backgroundTone < 0 || (!vb.singlePanel && Look.lumGrid.length > 0))
            ? Look.lumAt(vb.atRight ? vb.host.screenW - vb.barW - vb.gap : vb.gap, 0,
                         vb.barW, vb.host.screenH, vb.host.screenW, vb.host.screenH)
            : barLens.backgroundTone
        alpha: Look.golden ? vb.lensOpacity : Math.min(1, vb.alpha + 0.14)
    }
    readonly property var gpal: gp
    readonly property color fg: Look.golden ? (gp.light ? Qt.rgba(0, 0, 0, 0.88) : "white") : goo ? gp.fg : "#F6F5F4"
    readonly property color dim: Look.liquid ? fg : goo ? gp.dim : Qt.rgba(0.965, 0.961, 0.957, 0.66)
    readonly property color bg: Look.sq ? gp.minSurface : (goo ? gp.surface : Qt.rgba(0.05, 0.05, 0.05, alpha))
    readonly property color line: goo || Look.golden ? "transparent" : Qt.rgba(1, 1, 1, 0.07)
    readonly property int nws: bc.workspaces ? bc.workspaces : 4
    function noClock(l) { return (l || []).map(function(m) { return m === "clock" ? "island" : m }) }
    readonly property var lay: bc.layout ? ({ top: noClock(bc.layout.left), mid: noClock(bc.layout.center), bottom: noClock(bc.layout.right) })
        : ({ top: ["launcher", "workspaces"], mid: ["island"], bottom: ["music", "tray", "volume", "bluetooth", "network", "battery", "notifications", "power"] })
    function menuY(it) { return Math.round(it.mapToItem(null, 0, it.height / 2).y) }

    // ---------- coming and going ----------
    // t: 0 gone .. 1 in place. It slides in from its edge when it comes (the bar moved here from the top, or was
    // turned on), and out when it goes
    property real t: 0
    readonly property real et: Look.liquid ? Look.settle(t) : 1 - Math.pow(1 - t, 3)
    property bool ready: false
    Behavior on t { enabled: Look.motionEnabled && vb.ready && !moveAnim.running; NumberAnimation { duration: Look.motionDuration(vb.on ? 460 : 220); easing.type: Easing.Linear } }
    onOnChanged: { t = on ? 1 : 0; Qt.callLater(reserve) }
    Timer { running: true; interval: 1200; onTriggered: { vb.atRight = vb.wantRight; vb.sty = vb.want; vb.ready = true; vb.t = vb.on ? 1 : 0 } }
    onWantRightChanged: if (ready && wantRight !== atRight) moveAnim.restart()
    onWantChanged: if (ready && want !== sty) moveAnim.restart()
    SequentialAnimation {
        id: moveAnim
        NumberAnimation { target: vb; property: "t"; to: 0; duration: Look.motionDuration(200); easing.type: Easing.Linear }
        ScriptAction { script: { vb.atRight = vb.wantRight; vb.sty = vb.want } }
        PauseAnimation { duration: Look.motionDuration(40) }
        NumberAnimation { target: vb; property: "t"; to: vb.on ? 1 : 0; duration: Look.motionDuration(460); easing.type: Easing.Linear }
    }

    // ---------- the launcher logo: your distro (Nerd Font), the app grid, the black hole or the moon ----------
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
    readonly property string logoKey: host.logoKey

    // ---------- the window ----------
    visible: !host.fullscreenActive && (on || t > 0.01)
    color: "transparent"
    readonly property var player: Player.has ? Player : null
    readonly property real vol: Vol.level
    readonly property bool muted: Vol.muted
    readonly property bool hasBatt: host.hasBatt
    readonly property real battPct: host.battPct
    readonly property bool charging: host.charging
    readonly property var svc: PowerBackend.controls
    readonly property var now: Look.golden ? host.now : legacyTime
    property var legacyTime: new Date()
    Timer { interval: 15000; running: vb.on && !Look.golden; repeat: true; triggeredOnStart: true; onTriggered: vb.legacyTime = new Date() }
    readonly property bool h12: host.h12
    function two(n) { return n < 10 ? "0" + n : "" + n }

    // The stored left, center and right groups map to top, middle and bottom here.
    component Zone: Column {
        id: zone
        required property string side
        property var mods: []
        readonly property var savedGroups: (vb.sty === "islands" || vb.pills)
            ? undefined : ((vb.bc.layout || {}).groups || {})[side]
        readonly property bool custom: Array.isArray(savedGroups)
        readonly property var groups: BarGroups.partition(mods, savedGroups, vb.pills)
        readonly property var pillItems: children.filter(child => child.pillBackground && child.visible)
        width: vb.barW
        spacing: 8

        Repeater {
            model: zone.groups
            delegate: Rectangle {
                id: group
                required property var modelData
                readonly property bool legacyPill: vb.pills && !zone.custom
                readonly property bool pillBackground: !vb.notch && (zone.custom || vb.zoned || legacyPill)
                readonly property real inset: pillBackground && !legacyPill ? 8 : 0
                width: vb.barW
                height: modules.implicitHeight > 0 ? modules.implicitHeight + 2 * inset : 0
                visible: height > 0
                radius: Look.sq ? 0 : width / 2
                ShellGlass { id: pillGlass; materialRole: liveGlass ? "dock" : "regular"; opacity: vb.lensOpacity; dark: !gp.light; replaceBase: false; fineEdges: true; on: Look.liquid && group.pillBackground && !vb.singlePanel }
                color: pillGlass.painted || !pillBackground || (Look.golden && vb.singlePanel) ? "transparent" : zone.custom && (vb.flat || vb.sty === "island") ? Qt.lighter(vb.bg, 2.7) : vb.bg
                border.width: !pillGlass.painted && pillBackground && !vb.goo ? 1 : 0
                border.color: vb.line

                Shadow {
                    z: -1; anchors.fill: parent; radius: group.radius
                    on: Look.golden && vb.host.shadowOn && !vb.singlePanel && !vb.hug && group.pillBackground
                    size: Math.min(Look.shadowSize * 0.5, vb.gap)
                    strength: Look.shadowStrength * vb.lensOpacity
                }
                Column {
                    id: modules
                    y: group.inset
                    spacing: 6
                    Repeater {
                        model: group.modelData
                        delegate: Item {
                            readonly property bool shows: ld.item !== null && vb.modShows(modelData)
                            visible: shows
                            width: vb.barW
                            height: !shows ? 0 : group.legacyPill ? Math.max(vb.barW, ld.item.height + 12) : ld.item.height
                            HoverHandler { id: menuHover; enabled: Look.golden && vb.host.menuHover(modelData) }
                            Rectangle {
                                visible: Look.golden; anchors.centerIn: parent
                                width: parent.width - 6; height: parent.height + 6; radius: 12
                                color: gp.light ? "black" : "white"
                                opacity: Look.golden && vb.host.menuOpen(modelData) ? 0.12 : menuHover.hovered ? 0.10 : 0
                                Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140) } }
                            }
                            Loader { id: ld; anchors.centerIn: parent; sourceComponent: vb.compFor(modelData) }
                        }
                    }
                }
            }
        }
    }

    // ---------- the panel ----------
    Item {
        id: content
        x: vb.atRight ? vb.backingWidth - vb.barW - vb.gap : vb.gap; y: vb.gap
        width: vb.barW; height: parent.height - 2 * vb.gap
        opacity: Math.min(1, vb.et * 1.4)
        transform: [
            Translate { x: (1 - vb.et) * (vb.atRight ? 1 : -1) * (vb.reservedDepth + 12) },
            Translate {
                x: vb.concealed ? (vb.atRight ? 1 : -1) * (vb.reservedDepth + 12) : 0
                Behavior on x { enabled: Look.motionEnabled && vb.ready; NumberAnimation { id: hideMotion; duration: Look.motionDuration(360); easing.type: vb.concealed ? Easing.InCubic : Easing.OutCubic } }
            }
        ]

        // island / flat: one background behind everything
        Rectangle {
            id: panel
            ShellGlass { id: barLens; materialRole: liveGlass ? "dock" : "regular"; opacity: vb.lensOpacity; sampleInk: Look.golden; dark: !gp.light }
            Frame { }      // V4.98 Minimal mode
            Shadow {
                z: -1; anchors.fill: parent; radius: panel.radius
                on: Look.golden && vb.host.shadowOn && (vb.card || vb.sty === "island")
                size: Math.min(Look.shadowSize * 0.5, vb.gap)
                strength: Look.shadowStrength * vb.lensOpacity
            }
            anchors.fill: parent
            visible: vb.singlePanel
            radius: Look.sq || vb.flat || vb.framed ? 0 : vb.card ? 18 : vb.barW / 2
            color: vb.framed || vb.card ? vb.host.frameFill : vb.bg
            border.width: vb.flat || vb.framed ? 0 : 1
            border.color: vb.line
            Rectangle { visible: vb.flat && !Look.golden; width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.09)
                x: vb.atRight ? 0 : parent.width - 1 }
        }
        // The top bar's paths are rotated, while glyphs and hit targets stay upright.
        readonly property real pathDepth: vb.barW + vb.gap
        readonly property real spine: vb.barW / 2 + (vb.atRight ? vb.gap : -vb.gap) / 2
        readonly property real zoneGap: 22
        readonly property real zonesHeight: zTop.height + zMid.height + zBot.height +
            zoneGap * Math.max(0, Number(zTop.height > 0) + Number(zMid.height > 0) + Number(zBot.height > 0) - 1)
        readonly property real startY: Math.round((height - zonesHeight) / 2)
        readonly property real margin: vb.hug ? 8 : (vb.zoned || vb.pills ? 0 : 10)
        Loader {
            active: vb.notch && content.zonesHeight > 0
            width: content.zonesHeight + 2 * 14 + 40
            height: content.pathDepth
            x: content.spine - width / 2
            y: (content.height - height) / 2
            rotation: 90
            sourceComponent: NotchShape {
                fill: vb.host.notchColor
                flip: !vb.atRight
                shadow: vb.host.shadowOn
            }
        }
        Repeater {
            model: vb.hug && vb.bc.edge_frame !== false ? [zTop, zMid, zBot] : []
            delegate: HugShape {
                required property var modelData
                visible: modelData.height > 0
                openL: modelData === zTop
                openR: modelData === zBot
                readonly property real first: openL ? -vb.gap : modelData.y - ear - 7
                readonly property real last: openR ? content.height + vb.gap : modelData.y + modelData.height + ear + 7
                width: last - first
                height: content.pathDepth
                x: content.spine - width / 2
                y: (first + last - height) / 2
                rotation: 90
                flip: !vb.atRight
                fill: vb.host.edgeColor
                shadow: vb.host.shadowOn
            }
        }
        Zone { id: zTop; side: "left"; mods: vb.lay.top || []; y: vb.notch ? content.startY : content.margin }
        Zone { id: zMid; side: "center"; mods: vb.lay.mid || []
            y: vb.notch ? zTop.y + zTop.height + (zTop.height > 0 ? content.zoneGap : 0) : (parent.height - height) / 2 }
        Zone { id: zBot; side: "right"; mods: vb.lay.bottom || []
            y: vb.notch ? zMid.y + zMid.height + (zMid.height > 0 ? content.zoneGap : 0) : parent.height - height - content.margin }
    }

    // a module with nothing to show right now takes no room (music without a player, a battery on a desktop)
    function modShows(n) { return n === "media" ? player !== null : (n === "battery" ? hasBatt : true) }
    function compFor(n) {
        switch (n) {
        case "launcher": return cLauncher
        case "workspaces": return cWs
        case "island": case "clock": return cClock
        case "media": return cMedia
        case "tray": return null
        case "volume": return cVolume
        case "network": return cNet
        case "bluetooth": return cBt
        case "battery": return cBatt
        case "notifications": return cNotif
        case "power": return cPower
        case "visualizer": return cViz
        case "weather": return cWeather
        case "sysmon": return cSysmon
        case "date": return cDate
        case "music": return cMusic
        }
        return null                     // the window title has no room standing up
    }

    // one round icon button
    component Btn: Item {
        id: b
        property string icon: ""
        property string glyph: ""
        property color tint: vb.fg
        property real isz: 19
        signal hit(var mouse)
        signal wheel(var e)
        width: vb.barW - 10; height: width
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (width / 2); color: vb.fg; opacity: !Look.golden && bm.containsMouse ? 0.1 : 0
            Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140) } } }
        MIcon { anchors.centerIn: parent; size: b.isz; name: b.icon; glyph: b.glyph; color: b.tint }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(m) { Sfx.play("click"); b.hit(m) }
            onWheel: function(e) { b.wheel(e) } }
    }

    Component { id: cLauncher
        Item { width: vb.barW - 6; height: width
            readonly property bool ink: vb.goo
            Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (lm.pressed ? width * 0.3 : width / 2); visible: vb.goo
                color: gp.mono ? gp.container : gp.primary; scale: lm.containsMouse ? 1.06 : 1
                Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
                Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(180); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } } }
            Loader { active: vb.logoKey === "blackhole"; anchors.centerIn: parent; width: parent.width; height: width
                sourceComponent: BlackHoleMark { size: vb.barW - 6; extras: false
                readonly property var pl: vb.logoPal("blackhole"); hot: pl[0]; warm: pl[1]; cool: pl[2]; glowColor: pl[3]
                running: visible && !Look.lite && (vb.bc.logo_move === true) } }
            Loader { active: vb.logoKey === "moon"; anchors.centerIn: parent; width: parent.width; height: width
                sourceComponent: MoonMark { size: vb.barW - 6 - 8; extras: false
                readonly property var pl: vb.logoPal("moon"); moonTop: pl[0]; moonBottom: pl[1]; glowColor: pl[3]
                running: visible && !Look.lite && (vb.bc.logo_move === true) } }
            MIcon { visible: vb.logoKey === "apps"; anchors.centerIn: parent; name: "apps"; glyph: String.fromCodePoint(0xF003B); size: 18
                color: vb.goo ? (gp.mono ? gp.inkContainer : gp.inkPrimary) : vb.fg }
            // your distro's logo (Settings > DarkShadow bar > Launcher icon: auto)
            Text {
                id: logoGlyph
                visible: vb.logoKey !== "apps" && vb.logoKey !== "blackhole" && vb.logoKey !== "moon"
                readonly property bool isArch: vb.logoKey === "arch"
                TextMetrics { id: logoMetrics; font: logoGlyph.font; text: logoGlyph.text }
                readonly property rect ink: logoMetrics.tightBoundingRect
                anchors.centerIn: parent
                anchors.alignWhenCentered: !isArch
                anchors.horizontalCenterOffset: isArch ? ((width - ink.width) / 2 - ink.x) * scale : 1
                anchors.verticalCenterOffset: isArch ? ((height - ink.height) / 2 - baselineOffset - ink.y) * scale : 0
                text: vb.logos[vb.logoKey] !== undefined ? String.fromCodePoint(vb.logos[vb.logoKey]) : ""
                font.family: Fonts.icons; font.pixelSize: 18; color: vb.goo ? (gp.mono ? gp.inkContainer : gp.inkPrimary) : vb.fg
                scale: lm.containsMouse ? 1.12 : 1; Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } } }
            MouseArea { id: lm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { Sfx.play("click"); vb.host.panel("launcher") } }
        }
    }

    Component { id: cWs
        Column {
            spacing: 4
            Loader {
                active: Look.golden
                visible: active
                sourceComponent: Item {
                    width: vb.barW
                    height: strip.width
                    WsStrip { id: strip; anchors.centerIn: parent; host: vb.host; h: vb.barW; rotation: 90 }
                }
            }
            Repeater {
                model: Look.golden ? [] : Wm.barIds(vb.nws)
                delegate: Item {
                    readonly property int wid: modelData
                    readonly property bool act: Wm.focusedId === wid
                    readonly property bool occ: Wm.occupied(wid)
                    width: vb.barW - 10; height: act ? 34 : 16
                    Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }
                    Rectangle {
                        anchors.centerIn: parent
                        width: act ? 10 : (occ ? 9 : 6); height: act ? parent.height - 6 : width; radius: Look.sq ? 0 : (width / 2)
                        color: act ? (vb.goo ? gp.primary : vb.fg) : (occ ? vb.fg : vb.dim)
                        opacity: act ? 1 : (occ ? 0.75 : 0.35)
                        Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutCubic } }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Wm.goWs(wid, vb.nws) }
                }
            }
            // the wheel over the dots: one workspace per notch
            property real sum: 0
            WheelHandler { enabled: !Look.golden; onWheel: function(e) { parent.sum += e.angleDelta.y; while (Math.abs(parent.sum) >= 120) { Wm.goWs(parent.sum > 0 ? "e-1" : "e+1"); parent.sum -= (parent.sum > 0 ? 120 : -120) } } }
        }
    }

    Component { id: cClock
        Rectangle {
            width: vb.barW - 8; height: cc.implicitHeight + 16; radius: Look.sq ? 0 : (width / 2)
            color: vb.goo ? gp.container : "transparent"
            Column { id: cc; anchors.centerIn: parent; spacing: -2
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: vb.h12 ? String((vb.now.getHours() + 11) % 12 + 1) : vb.two(vb.now.getHours())
                    color: vb.goo ? gp.inkContainer : vb.fg; font.family: Fonts.main; font.pixelSize: 16; font.weight: Font.Bold }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: vb.two(vb.now.getMinutes())
                    color: vb.goo ? gp.inkContainer : vb.fg; opacity: 0.8; font.family: Fonts.main; font.pixelSize: 16; font.weight: Font.Medium }
                Text { visible: Look.golden && vb.bc.seconds === true
                    anchors.horizontalCenter: parent.horizontalCenter; text: vb.two(vb.now.getSeconds())
                    color: vb.goo ? gp.inkContainer : vb.dim; opacity: 0.7; font.family: Fonts.main; font.pixelSize: 12 }
                Text { visible: !Look.golden || vb.bc.island_date !== false
                    anchors.horizontalCenter: parent.horizontalCenter; topPadding: 4; text: vb.now.getDate() + "." + vb.two(vb.now.getMonth() + 1)
                    color: vb.goo ? gp.inkContainer : vb.dim; opacity: 0.7; font.family: Fonts.main; font.pixelSize: 10 }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); vb.host.openToday() } }
        }
    }

    Component { id: cMedia
        Btn { visible: vb.player !== null; icon: vb.player && vb.player.playing ? "pause" : "music_note"; glyph: String.fromCodePoint(vb.player && vb.player.playing ? 0xF03E4 : 0xF075A)
            onHit: function(m) { if (vb.player) Player.toggle() } }
    }

    Component { id: cVolume
        Btn { id: vbtn; icon: vb.muted ? "volume_off" : (vb.vol < 0.34 ? "volume_mute" : (vb.vol < 0.67 ? "volume_down" : "volume_up"))
            glyph: String.fromCodePoint(vb.muted ? 0xF0581 : (vb.vol < 0.34 ? 0xF057F : (vb.vol < 0.67 ? 0xF0580 : 0xF057E)))
            tint: vb.muted ? vb.dim : vb.fg; isz: 20
            onHit: function(m) {
                if (m.button === Qt.LeftButton) vb.host.showVolume(0, vb.menuY(vbtn))
                else Vol.toggleMute()
            }
            onWheel: function(e) { Vol.nudge(null, Look.notches(e) * 0.04) } }
    }
    Component { id: cNet
        Btn { id: nbtn; icon: vb.svc.wifi ? "wifi" : "wifi_off"; glyph: String.fromCodePoint(vb.svc.wifi ? 0xF05A9 : 0xF05AA); tint: vb.svc.wifi ? vb.fg : Look.golden ? Qt.alpha(vb.fg, 0.6) : vb.dim
            isz: Look.golden && !vb.svc.wifi ? 15 : 19
            Component.onCompleted: PowerBackend.refreshControls()
            onHit: function(m) { if (m.button === Qt.LeftButton) vb.host.showWireless("wifi", 0, vb.menuY(nbtn)); else Qt.openUrlExternally("ms-settings:network-wifi") } }
    }
    Component { id: cBt
        Btn { id: bbtn; icon: vb.svc.bluetooth ? "bluetooth" : "bluetooth_disabled"; glyph: String.fromCodePoint(vb.svc.bluetooth ? 0xF00AF : 0xF00B2); tint: vb.svc.bluetooth ? vb.fg : Look.golden ? Qt.alpha(vb.fg, 0.6) : vb.dim
            isz: Look.golden && !vb.svc.bluetooth ? 15 : 19
            Component.onCompleted: PowerBackend.refreshControls()
            onHit: function(m) { if (m.button === Qt.LeftButton) vb.host.showWireless("bluetooth", 0, vb.menuY(bbtn)); else Qt.openUrlExternally("ms-settings:bluetooth") } }
    }
    Component { id: cBatt
        Column { visible: vb.hasBatt; spacing: 1
            MIcon { anchors.horizontalCenter: parent.horizontalCenter; size: 17; color: !vb.charging && vb.battPct <= (Look.golden ? 20 : 15) ? (Look.golden ? "#ff3b30" : "#ff6b6b") : vb.fg
                name: vb.charging ? "battery_charging_full" : "battery_full"; glyph: String.fromCodePoint(vb.charging ? 0xF0084 : 0xF0079) }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: vb.battPct; color: vb.dim; font.family: Fonts.main; font.pixelSize: 10 }
        }
    }
    Component { id: cNotif
        Btn { icon: vb.host.notifications.dnd ? "notifications_off" : "notifications"; glyph: String.fromCodePoint(vb.host.notifications.dnd ? 0xF009B : 0xF009A); tint: vb.host.notifications.dnd ? vb.dim : vb.fg
            onHit: function(m) { if (m.button === Qt.RightButton) ConfigBackend.setDnd(!vb.host.notifications.dnd); else vb.host.panel("notifications") } }
    }
    Component { id: cPower
        Btn { id: pbtn; icon: "power_settings_new"; glyph: String.fromCodePoint(0xF0425); tint: Look.golden ? vb.fg : "#ff8a80"
            onHit: function(m) { vb.host.panel("power", 0, vb.menuY(pbtn)) } }
    }
    // Weather, System, Date: their cards open at the top of the screen, beside this bar (Bar.qml shows them)
    function pop(k) { ConfigBackend.barPopup("vbar " + k + " " + (atRight ? host.screenW - 420 : 230)) }
    readonly property var wx: host.wx
    Component { id: cWeather
        Item { width: vb.barW - 10; height: wc.implicitHeight + 6
            Column { id: wc; anchors.centerIn: parent; spacing: 0
                WxIcon { anchors.horizontalCenter: parent.horizontalCenter; size: 18; cond: vb.wx ? vb.wx.cond : ""; color: vb.goo ? gp.primary : vb.fg }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: vb.wx ? vb.wx.temp + "°" : "--"; color: vb.fg; font.family: Fonts.main; font.pixelSize: 11 } }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("click"); vb.pop("weather") } }
        }
    }
    Component { id: cSysmon
        Btn { icon: "monitoring"; glyph: String.fromCodePoint(0xF0128); onHit: function(m) { vb.pop("system") } }
    }
    Component { id: cViz
        BarViz {
            vertical: true
            style: Vibe.barStyle
            size: Look.golden ? Vibe.barSize : "medium"
            thick: vb.barW - 18
            active: vb.on
            color: Look.golden || vb.goo ? gp.primary : vb.fg
            ink: gp.fg
        }
    }
    Component { id: cMusic
        Btn { icon: "music_note"; glyph: String.fromCodePoint(0xF075A); onHit: function(m) { vb.pop("music") } }
    }
    Component { id: cDate
        Btn { icon: "calendar_month"; glyph: String.fromCodePoint(0xF00F0); onHit: function(m) { vb.pop("calendar") } }
    }
}
