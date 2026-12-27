import QtQuick
import PonieShell.Backend 1.0

// rice-desktop/GamePanel.qml @ f311fd2
Window {
    required property var host
    title: "PonieShell Game Bar"
    // A hidden transient parent would also hide the panel opened by Win+G.
    transientParent: host.visible ? host : null
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    x: host.screenX; y: host.screenY; width: host.screenW; height: host.screenH
    visible: open || t > 0.01
    color: "transparent"
    onClosing: open = false
    onActiveChanged: if (!active && open && t === 1) open = false
    id: gp
    property bool open: false
    property real t: 0
    // t runs evenly in time; the panel and each part ease on their own (quick start, long soft landing, like
    // Material 3's emphasized-decelerate), one after another from the top. Closing is a short accelerating fade.
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(gp.open ? 760 : 260); easing.type: Easing.Linear } }
    function ease(p) { return 1 - Math.pow(1 - p, 4) }
    readonly property real et: Look.liquid ? Look.settle(t) : ease(t)
    function stg(i) { return ease(Math.max(0, Math.min(1, (gp.t - 0.08 - i * 0.04) / 0.6))) }   // i up to 8
    onOpenChanged: { t = open ? 1 : 0; if (open) { game = ActiveWindowBackend.title || Tr.t("Desktop"); refresh(); raise(); requestActivate() } }

    // The game bar also runs in Lite mode. Its mixer reads these same colors.
    NPal { id: gamePal; theme: "shell"; alpha: gp.alpha }
    readonly property real hue: Look.accent.hslHue < 0 ? 0.55 : Look.accent.hslHue
    readonly property bool mono: Look.accent.hslHue < 0 || Look.accent.hslSaturation < 0.1
    readonly property real sat: mono ? 0 : Math.max(0.35, Math.min(0.85, Look.accent.hslSaturation))
    readonly property color primary: Look.macMode ? gamePal.primary : Qt.hsla(hue, sat, 0.78, 1)
    readonly property color inkPrimary: Look.macMode ? gamePal.inkPrimary : Qt.hsla(hue, Math.min(sat, 0.5), 0.13, 1)
    readonly property color container: Look.macMode ? gamePal.container : Qt.hsla(hue, sat * 0.35, 0.24, 1)
    readonly property color inkContainer: Look.macMode ? gamePal.inkContainer : Qt.hsla(hue, sat * 0.6, 0.88, 1)
    // Settings > Gaming > Game bar: how see-through it is and the blur behind it (desktop.json "gamebar")
    property var gb: ({})
    readonly property real alpha: Look.flat ? 1 : Math.max(0.2, Math.min(1, gb.opacity !== undefined ? Number(gb.opacity) : 0.9))
    readonly property bool blurOn: !Look.flat && gb.blur !== false
    readonly property color surface: Look.macMode ? gamePal.surface : Qt.hsla(hue, 0.08, 0.085, alpha)
    readonly property color card: Look.macMode ? gamePal.card : Qt.hsla(hue, 0.1, 0.14, Math.min(1, alpha + 0.1))
    readonly property color cardHi: Look.macMode ? gamePal.cardHi : Qt.hsla(hue, 0.12, 0.19, Math.min(1, alpha + 0.16))
    readonly property color fg: Look.macMode ? gamePal.fg : "#ECEDEE"
    readonly property color dim: Look.macMode ? gamePal.dim : "#A9ADB2"
    readonly property color track: Look.macMode ? gamePal.track : Qt.rgba(1, 1, 1, 0.1)
    readonly property var fx: ConfigBackend
    readonly property bool dnd: ConfigBackend.ccConfig.dnd === true
    readonly property bool micMuted: Vol.micMuted
    readonly property int notifCount: host.notifCount
    readonly property bool recording: ConfigBackend.recording
    readonly property real recStart: ConfigBackend.recordSince
    property string game: ""
    property date now: new Date()
    readonly property var stats: StatsBackend.stats
    readonly property bool haveGpu: stats.gpu.usage != null
    readonly property var st: ({cpu:stats.bar.cpu, ram:stats.bar.ram, ramu:stats.bar.ramu ?? 0,
        gpu:stats.gpu.usage ?? 0, gtemp:stats.gpu.temp ?? 0, temp:stats.cpu.temp ?? 0})
    function refresh() { now = new Date(); StatsBackend.sample(); StatsBackend.sampleGpu() }
    Timer { interval: 1000; running: gp.open; repeat: true; onTriggered: gp.refresh() }
    function two(n) { return n < 10 ? "0" + n : "" + n }
    readonly property string recTime: {
        if (!recStart) return "00:00:00"
        const t = Math.max(0, Math.floor(now.getTime() / 1000 - recStart))
        return two(Math.floor(t / 3600)) + ":" + two(Math.floor(t / 60) % 60) + ":" + two(t % 60)
    }
    Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.28 * gp.et) }
    MouseArea { anchors.fill: parent; onClicked: gp.open = false }
    Item { focus: gp.open; Keys.onEscapePressed: gp.open = false }

    // ---------- pieces ----------
    // a ring gauge: the used part is a wave, the rest a calm track; the heat sits in a chip above
    component Ring: Item {
        id: g
        property string name: "CPU"
        property real v: 0
        property int heat: 0
        property bool na: false
        width: 150; height: 150
        Canvas {
            id: rc
            anchors.fill: parent
            readonly property color ringColor: gp.primary
            readonly property color ringTrack: gp.track
            onRingColorChanged: requestPaint()
            onRingTrackChanged: requestPaint()
            property real vv: g.na ? 0 : g.v
            property real ph: 0
            readonly property bool wavy: Look.wavy
            readonly property real stroke: Look.golden ? Look.waveThick : 7
            onWavyChanged: if (Look.golden) requestPaint()
            onStrokeChanged: if (Look.golden) requestPaint()
            Behavior on vv { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(600); easing.type: Easing.OutCubic } }
            Timer { interval: Look.golden && Look.fps > 0 ? Math.max(33, Math.round(1000 / Look.fps)) : 33; repeat: true; running: gp.open && Look.motionEnabled && rc.wavy && !Look.lite && !g.na && (!Look.golden || (rc.vv > 0 && rc.vv < 100)); onTriggered: rc.ph = (Date.now() % 2000) / 2000 * Math.PI * 2 }  // ~30 a second (V4.84)
            onVvChanged: requestPaint(); onPhChanged: requestPaint()
            renderStrategy: Canvas.Cooperative
            onPaint: {
                const c = getContext("2d"); c.reset()
                const cx = width / 2, cy = height / 2 + 6, r = width / 2 - 14
                const len = Math.PI * 2 * Math.max(0.005, Math.min(1, vv / 100)), s = -Math.PI / 2
                c.lineCap = "round"; c.lineWidth = rc.stroke
                c.strokeStyle = rc.ringTrack
                if (Look.golden && vv <= 0) {
                    c.beginPath(); c.arc(cx, cy, r, 0, Math.PI * 2); c.stroke()
                    return
                }
                if (vv < 99 && (!Look.golden || len + 2 * 0.32 < Math.PI * 2)) { c.beginPath(); c.arc(cx, cy, r, s + len + 0.32, s + Math.PI * 2 - 0.32); c.stroke() }
                if (g.na) return
                c.strokeStyle = rc.ringColor; c.beginPath()
                const n = Math.max(10, Math.round(len * 18)), amp = (rc.wavy ? 2.6 : 0) * Math.sin(Math.PI * Math.min(1, vv / 100))
                for (let i = 0; i <= n; i++) { const a = s + len * i / n, rr = r + amp * Math.sin(a * 10 - ph); const x = cx + rr * Math.cos(a), y = cy + rr * Math.sin(a); if (i === 0) c.moveTo(x, y); else c.lineTo(x, y) }
                c.stroke()
            }
        }
        // the heat chip
        Rectangle {
            x: 6; y: 0
            height: 22; width: hr.implicitWidth + 16; radius: Look.sq ? 0 : (11)
            color: g.heat >= 85 ? Qt.rgba(1, 0.4, 0.4, 0.25) : gp.card
            Row { id: hr; anchors.centerIn: parent; spacing: 3
                MIcon { size: 12; name: "thermostat"; glyph: ""; color: gp.dim; anchors.verticalCenter: parent.verticalCenter }
                Text { text: g.heat > 0 ? g.heat + "°C" : "–°C"; color: gp.fg; font.family: Fonts.main; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter } }
        }
        Column {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 6
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.name; color: gp.dim; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: g.na ? Tr.t("N/A") : Math.round(g.v) + "%"; color: gp.fg; font.family: Fonts.numbers; font.pixelSize: 28; font.weight: Font.DemiBold }
        }
    }
    // a small round button
    component Pip: Rectangle {
        id: pb
        property string icon: ""
        property string glyph: ""
        property bool on: false
        property color onColor: gp.primary
        signal clicked()
        width: 46; height: 46
        radius: Look.sq ? 0 : (pm.pressed ? 14 : (on ? 16 : 23))
        color: on ? onColor : (pm.containsMouse ? gp.cardHi : gp.card)
        scale: pm.pressed ? 0.92 : 1
        Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutBack; easing.overshoot: 2 } }
        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
        Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(120) } }
        MIcon { anchors.centerIn: parent; size: 19; name: pb.icon; glyph: pb.glyph; color: pb.on ? gp.inkPrimary : gp.fg }
        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pb.clicked() }
    }
    // a stat card: icon, value, small chip
    component Stat: Rectangle {
        property string icon: ""
        property string glyph: ""
        property string label: ""
        property string value: ""
        property string chip: ""
        radius: Look.sq ? 0 : (20); color: gp.card
        Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 32; height: 32; radius: Look.sq ? 0 : (11); color: gp.container
            MIcon { anchors.centerIn: parent; size: 16; name: parent.parent.icon; glyph: parent.parent.glyph; color: gp.inkContainer } }
        Column { x: 52; anchors.verticalCenter: parent.verticalCenter
            Text { text: parent.parent.label; color: gp.dim; font.family: Fonts.main; font.pixelSize: 10 }
            Text { text: parent.parent.value; color: gp.fg; font.family: Fonts.numbers; font.pixelSize: 16; font.weight: Font.DemiBold } }
        Rectangle { visible: parent.chip !== ""; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
            width: ct.implicitWidth + 12; height: 20; radius: Look.sq ? 0 : (10); color: gp.cardHi
            Text { id: ct; anchors.centerIn: parent; text: parent.parent.chip; color: gp.dim; font.family: Fonts.main; font.pixelSize: 10 } }
    }
    // a thick slider with the icon inside, like the volume keys of a phone
    component Line: Item {
        id: ln
        property string icon: ""
        property string glyph: ""
        property real v: 0
        signal moved(real v)
        width: body.width; height: 44
        Rectangle {
            anchors.fill: parent; radius: Look.sq ? 0 : (22); color: gp.card
            clip: true
            Rectangle { width: Math.max(44, parent.width * ln.v); height: parent.height; radius: Look.sq ? 0 : (22); color: gp.primary
                Behavior on width { enabled: Look.motionEnabled && !lm.pressed; NumberAnimation { duration: Look.motionDuration(160) } } }
            MIcon { x: 14; anchors.verticalCenter: parent.verticalCenter; size: 18; name: ln.icon; glyph: ln.glyph; color: gp.inkPrimary }
            Text { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                text: Math.round(ln.v * 100) + "%"; color: ln.v > 0.85 ? gp.inkPrimary : gp.fg; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
        }
        MouseArea {
            id: lm; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            function at(x) { return Math.max(0, Math.min(1, x / width)) }
            onPressed: function(m) { ln.moved(at(m.x)) }
            onPositionChanged: function(m) { if (pressed) ln.moved(at(m.x)) }
            onWheel: function(e) { ln.moved(Math.max(0, Math.min(1, ln.v + Look.notches(e) * 0.05))) }
        }
    }

    // ---------- the panel: a slim column on the left ----------
    Shadow { x: panel.x; y: panel.y; width: panel.width; height: panel.height; radius: Look.sq ? 0 : (panel.radius); opacity: panel.opacity; scale: panel.scale; transformOrigin: Item.Left
        on: Look.shadows && Look.shadowPanels }
    Rectangle {
        id: panel
        ShellGlass {
            id: menuGlass
            materialRole: "menu"
            dark: !Look.macMode || !gamePal.light
            nativeBlur: Look.golden ? gp.blurOn : (Window.window?.systemGlass ?? true)
            opacity: Look.golden && !Look.reduceGlass ? gp.alpha * Look.glassOpacity : Look.glassOpacity
        }
        Frame { }      // V4.98 Minimal mode
        width: 372
        x: 12 - 72 * (1 - gp.et)
        scale: 0.94 + 0.06 * gp.et
        transformOrigin: Item.Left
        height: Math.min(parent.height - 24, body.implicitHeight + 32)
        anchors.verticalCenter: parent.verticalCenter
        radius: Look.sq ? 0 : (30)
        color: gp.surface
        border.width: Look.golden && menuGlass.painted ? 0 : 1; border.color: Look.macMode ? gamePal.line : Qt.rgba(1, 1, 1, 0.06)
        opacity: Math.min(1, gp.et * 1.5)
        clip: true
        MouseArea { anchors.fill: parent }       // clicks on the panel do not close it

        Flickable {
            anchors.fill: parent
            anchors.margins: 16
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Column {
                id: body
                width: parent.width
                spacing: 12

                // ---- header: time, status, close
                Item {
                    opacity: gp.stg(0); transform: Translate { x: (1 - gp.stg(0)) * -26 }
                    width: parent.width; height: 40
                    Rectangle { width: 40; height: 40; radius: Look.sq ? 0 : (14); color: gp.container
                        MIcon { anchors.centerIn: parent; size: 20; name: "sports_esports"; glyph: ""; color: gp.inkContainer; filled: true } }
                    Text { x: 50; anchors.verticalCenter: parent.verticalCenter; text: gp.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                        color: gp.fg; font.family: Fonts.numbers; font.pixelSize: 18; font.weight: Font.DemiBold }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Row { spacing: 3; anchors.verticalCenter: parent.verticalCenter
                            MIcon { size: 16; name: gp.dnd ? "notifications_off" : "notifications"; glyph: ""; color: gp.dim }
                            Text { text: gp.notifCount; color: gp.dim; font.family: Fonts.main; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter } }
                        Rectangle {
                            width: 34; height: 34; radius: Look.sq ? 0 : (17); color: xm.containsMouse ? gp.cardHi : gp.card
                            MIcon { anchors.centerIn: parent; size: 18; name: "close"; glyph: ""; color: gp.fg }
                            MouseArea { id: xm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: gp.open = false }
                        }
                    }
                }
                Text { width: parent.width; elide: Text.ElideRight; text: gp.game; color: gp.dim; font.family: Fonts.main; font.pixelSize: 12 }

                // ---- CPU and GPU
                Row {
                    opacity: gp.stg(1); transform: Translate { x: (1 - gp.stg(1)) * -26 }
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 18
                    Ring { name: "CPU"; v: gp.st.cpu; heat: gp.st.temp }
                    Ring { name: "GPU"; v: gp.st.gpu; heat: gp.st.gtemp; na: !gp.haveGpu }
                }
                // ---- capture: record (with the time), screenshot, microphone, Do Not Disturb
                Row {
                    id: captureRow
                    opacity: gp.stg(3); transform: Translate { x: (1 - gp.stg(3)) * -26 }
                    spacing: 8
                    Rectangle {
                        id: recordButton
                        width: body.width - 3 * (cameraButton.width + captureRow.spacing); height: cameraButton.height
                        radius: Look.sq ? 0 : (rm.pressed ? 14 : 23)
                        color: gp.recording ? Qt.rgba(1, 0.35, 0.35, 0.22) : (rm.containsMouse ? gp.cardHi : gp.card)
                        Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
                        Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
                        Row {
                            anchors.centerIn: parent; spacing: 10
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 14; height: 14; radius: Look.sq ? 0 : (gp.recording ? 3 : 7); color: "#ff5c5c"
                                Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
                            }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: gp.recording ? gp.recTime : Tr.t("Record")
                                color: gp.fg; font.family: Fonts.numbers; font.pixelSize: 14; font.weight: Font.Medium }
                        }
                        MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (gp.recording) ConfigBackend.toggleRecord()
                                else { gp.open = false; ConfigBackend.runAction("record") }
                            } }
                    }
                    Pip { id: cameraButton; icon: "photo_camera"; glyph: ""; onClicked: { gp.open = false; shotT.restart() } }
                    Pip { icon: gp.micMuted ? "mic_off" : "mic"; glyph: gp.micMuted ? "󰍭" : "󰍬"
                        on: gp.micMuted; onColor: Look.macMode ? "#ff3b30" : "#FFB4AB"
                        onClicked: Vol.toggleMic() }
                    Pip { icon: gp.dnd ? "notifications_off" : "notifications"; glyph: ""; on: gp.dnd
                        onClicked: ConfigBackend.setDnd(!gp.dnd) }
                }
                Timer { id: shotT; interval: 450; onTriggered: ConfigBackend.runAction("snip") }

                // ---- RAM and recordings
                Row {
                    opacity: gp.stg(4); transform: Translate { x: (1 - gp.stg(4)) * -26 }
                    spacing: captureRow.spacing
                    Stat {
                        width: recordButton.width; height: recordButton.height
                        icon: "memory"; glyph: "󰍛"; label: "RAM"; value: gp.st.ram + "%"; chip: gp.st.ramu + " GB"
                    }
                    Pip { icon: "folder"; glyph: ""; onClicked: { gp.open = false; ConfigBackend.recordFolder() } }
                    Pip { icon: "settings"; glyph: ""; onClicked: { gp.open = false; ConfigBackend.openSettings("recorder") } }
                    Pip { icon: "monitor_heart"; glyph: ""; onClicked: { gp.open = false; ConfigBackend.openTaskManager() } }
                }
                Text { width: parent.width; visible: text.length > 0; text: ConfigBackend.recordResult; elide: Text.ElideMiddle; color: gp.dim; font.family: Fonts.main; font.pixelSize: 12 }
                Rectangle {
                    opacity: gp.stg(6); transform: Translate { x: (1 - gp.stg(6)) * -26 }
                    readonly property bool on: gp.fx.gaming === true
                    width: parent.width; height: 56; radius: Look.sq ? 0 : (22)
                    color: on ? gp.container : (gm.containsMouse ? gp.cardHi : gp.card)
                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
                    MIcon { x: 16; anchors.verticalCenter: parent.verticalCenter; size: 20; name: "sports_esports"; glyph: ""; color: parent.on ? gp.primary : gp.fg; filled: parent.on }
                    Column { x: 48; anchors.verticalCenter: parent.verticalCenter
                        Text { text: Tr.t("Gaming mode"); color: gp.fg; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
                        Text { text: parent.parent.on ? Tr.t("On: effects are off") : Tr.t("Turns off blur, animations and shadows"); color: parent.parent.on ? gp.inkContainer : gp.dim; font.family: Fonts.main; font.pixelSize: 11 } }
                    MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: ConfigBackend.gaming = !ConfigBackend.gaming }
                }
                Loader {
                    active: gp.open; width: parent.width; opacity: gp.stg(7)
                    sourceComponent: AudioMixer { pal: gp }
                }
            }
        }
    }
}
