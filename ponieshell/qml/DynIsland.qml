import QtQuick
import PonieShell.Backend 1.0

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/DynIsland.qml
// Bar-embedded pill (idle, ws, volume, mic, charge) + lazy-loaded IslandCardWindow for expanded cards.
Item {
    id: isl
    property var bar: null
    property var pal: null
    readonly property int bh: bar ? bar.barH : 38
    readonly property bool down: !bar || !bar.atBottom
    readonly property var cfg: bar ? bar.bc : ({})
    readonly property bool dynamic: cfg.island_dynamic !== false
    function on(k) { return dynamic && cfg[k] !== false }

    property var nf: null
    property var note: null
    readonly property bool micMuted: Vol.micMuted
    Instantiator { model: isl.visible && isl.cardWant === "media" ? 1 : 0; delegate: QtObject { Component.onCompleted: Player.hold(); Component.onDestruction: Player.release() } }
    onMicMutedChanged: if (ready && !ghost && on("island_volume")) show("mic", 1600)
    Connections {
        target: isl.nf
        ignoreUnknownSignals: true
        function onIslandNotification(n) {
            if (isl.ghost || !isl.bar) return
            isl.note = n
            if (Look.motionEnabled) bump.restart()
            noteRun.stop(); isl.noteLeft = 1; noteRun.duration = isl.noteLife; noteRun.start()
        }
        function onIslandTakesChanged() {
            if (!isl.nf.islandTakes && isl.note) { noteRun.stop(); isl.note = null }
        }
    }
    // it stays while the wave runs out; pointing at it holds the wave
    readonly property int noteLife: nf ? Math.max(3, nf.timeout) * 1000 : 5000
    property real noteLeft: 1
    NumberAnimation { id: noteRun; target: isl; property: "noteLeft"; to: 0; paused: running && isl.hovering }
    onNoteLeftChanged: if (noteLeft <= 0.001 && note) note = null

    readonly property var shortWeather: (StatsBackend.weather.short ?? "").split("|")
    readonly property string wCond: (shortWeather[0] ?? "").trim()
    readonly property string wTemp: (shortWeather[1] ?? "").trim().replace(/^\+/, "")
    readonly property string wPlace: (shortWeather[2] ?? "").trim()
    Timer {
        interval: 1800000; repeat: true; triggeredOnStart: true
        running: isl.visible && (!isl.ghost || isl.infoOpen) && isl.cfg.island_weather !== false
        onTriggered: StatsBackend.refreshWx(false)
    }
    function wGlyph(c) {
        const s = String(c).toLowerCase()
        if (s.indexOf("thunder") >= 0) return ""
        if (s.indexOf("snow") >= 0 || s.indexOf("sleet") >= 0 || s.indexOf("ice") >= 0) return ""
        if (s.indexOf("rain") >= 0 || s.indexOf("drizzle") >= 0 || s.indexOf("shower") >= 0) return ""
        if (s.indexOf("fog") >= 0 || s.indexOf("mist") >= 0) return ""
        if (s.indexOf("cloud") >= 0 || s.indexOf("overcast") >= 0) return ""
        return ""
    }
    // the player closes by itself when nothing plays any more
    onPlayingChanged: if (!playing && !hovering) { pinT.restart(); closeT.restart() }
    readonly property bool playing: Player.playing

    // ---------- state ----------
    property string flash: ""              // volume | mic | ws | charge
    property bool hoverOpen: false
    property bool infoOpen: false
    property string infoTab: "today"
    property bool cardHovered: false
    property bool cardAlive: false
    readonly property string mode: flash !== "" ? flash : (bar && bar.recOn ? "rec" : "idle")
    readonly property string cardWant: note ? "notif" : infoOpen ? "info" : (hoverOpen && Player.has && !ghost ? "media" : "")
    readonly property bool big: cardWant !== ""
    property string cardMode: "info"
    onCardWantChanged: {
        if (cardWant !== "") {
            cardMode = cardWant
            cardAlive = true
        }
    }
    readonly property real cw: cardMode === "notif" ? 440 : (cardMode === "info" ? 520 : 470)
    readonly property real audioMaxHeight: Math.min(414, (bar ? bar.screenH : 720) - bh - 36)
    property real audioHeight: 0
    readonly property real infoHeight: infoTab === "audio" ? Math.min(audioMaxHeight, Math.max(206, audioHeight)) : 318
    readonly property real ch: cardMode === "notif" ? 96 : (cardMode === "info" ? infoHeight : 184)

    function show(what, ms) {
        if (flash !== what && Look.motionEnabled) bump.restart()
        flash = what
        flashT.interval = ms
        flashT.restart()
    }
    property real squeeze: 0
    SequentialAnimation {
        id: bump
        NumberAnimation { target: isl; property: "squeeze"; to: 1; duration: Look.motionDuration(110); easing.type: Easing.OutQuad }
        NumberAnimation { target: isl; property: "squeeze"; to: 0; duration: Look.motionDuration(420); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 2.2 }
    }
    Timer { id: flashT; onTriggered: isl.flash = "" }

    property bool ghost: false
    readonly property bool sticky: big && infoOpen
    onInfoOpenChanged: if (!infoOpen) pinT.stop()
    function closeCards() { infoOpen = false; hoverOpen = false }
    function openInfo(tab, toggle) {
        if (toggle && infoOpen && infoTab === tab) { infoOpen = false; return }
        infoTab = tab; hoverOpen = false; infoOpen = true
        if (Look.motionEnabled) bump.restart()
        if (!hovering) pinT.restart()
    }

    property bool ready: false
    Timer { running: true; interval: 2500; onTriggered: isl.ready = true }
    readonly property real vol: bar ? bar.vol : 0
    readonly property bool muted: bar ? bar.muted : false
    readonly property bool plugged: bar ? bar.plugged : false
    readonly property int wsId: bar ? bar.focusedId : 1
    readonly property bool audioOpen: infoOpen && infoTab === "audio"
    onVolChanged: if (ready && !ghost && !audioOpen && on("island_volume")) show("volume", 1600)
    onMutedChanged: if (ready && !ghost && !audioOpen && on("island_volume")) show("volume", 1600)
    onPluggedChanged: if (ready && !ghost && bar && bar.hasBatt && on("island_charge")) show("charge", 3200)
    onWsIdChanged: if (ready && !ghost && on("island_ws") && flash !== "volume") show("ws", 1100)

    // ---------- size ----------
    readonly property bool showDate: cfg.island_date !== false
    readonly property real tw: {
        switch (mode) {
        case "volume": case "mic": return 300
        case "ws": return Math.max(190, wsRow.implicitWidth + 40)
        case "rec": return recRow.implicitWidth + 30
        case "charge": return 340
        }
        return idleRow.implicitWidth + 30
    }
    readonly property string pillMode: mode
    property string faceNow: pillMode
    onPillModeChanged: {
        if (!Look.motionEnabled) { faceNow = pillMode; return }
        faceNow = ""
        swapT.restart()
    }
    Timer { id: swapT; interval: 70; onTriggered: isl.faceNow = isl.pillMode }
    property color fill: pal ? pal.surface : "#141414"
    property bool flatRest: false
    property real areaW: 1920
    property real partMid: -1
    readonly property real restW: ghost ? 0 : tw
    width: Math.round(restW)
    height: bh
    Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(Look.lite ? 180 : 300); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }

    // hover / auto-close
    readonly property bool hovering: hov.hovered || cardHovered
    HoverHandler { id: hov }
    onHoveringChanged: {
        if (hovering) { closeT.stop(); pinT.stop(); if (on("island_hover") && !big && !ghost) openT.restart() }
        else { openT.stop(); closeT.restart(); if (infoOpen) pinT.restart() }
    }
    Timer { id: openT; interval: 280; onTriggered: isl.hoverOpen = Player.has }
    Timer { id: closeT; interval: 450; onTriggered: isl.hoverOpen = false }
    Timer { id: pinT; interval: Math.max(2, isl.cfg.island_close ?? 4) * 1000; onTriggered: isl.infoOpen = false }

    // ---------- the pill shape ----------
    Shadow {
        anchors.fill: bg
        radius: Look.sq ? 0 : bg.radius
        on: Look.shadows && Look.shadowBar && !isl.flatRest && !isl.ghost
            && (!Look.golden || !isl.bar || (isl.bar.shadowOn && !isl.bar.framed))
        size: Look.shadowSize * 0.5
        strength: Look.shadowStrength * (Look.golden ? islandGlass.opacity : 1)
    }

    readonly property bool breathe: Vibe.island && isl.visible && Player.playing && Look.motionEnabled && !isl.ghost && !Look.lite && !isl.big && isl.pillMode === "idle"
    VibeUser { active: isl.breathe }
    Rectangle {
        anchors.fill: bg; anchors.margins: -2 - 3 * Vibe.level
        radius: Look.sq ? 0 : height / 2
        color: "transparent"
        border.width: 1.5 + 1.5 * Vibe.level
        border.color: isl.pal ? isl.pal.primary : Look.accentHi
        opacity: isl.breathe ? 0.15 + 0.75 * Vibe.level : 0
        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(120) } }
        visible: opacity > 0.01
    }
    Rectangle {
        anchors.fill: bg; anchors.margins: -6 - 6 * Vibe.level
        radius: Look.sq ? 0 : height / 2
        color: "transparent"
        border.width: 4
        border.color: isl.pal ? isl.pal.primary : Look.accentHi
        opacity: isl.breathe ? 0.18 * Vibe.level + 0.2 * Vibe.kick : 0
        visible: opacity > 0.01
    }
    Rectangle {
        id: bg
        anchors.fill: parent
        visible: !isl.ghost
        transform: Scale { origin.x: bg.width / 2; origin.y: bg.height / 2; xScale: 1 + 0.035 * isl.squeeze; yScale: 1 - 0.09 * isl.squeeze }
        radius: Look.sq ? 0 : (height / 2)
        color: islandGlass.painted || isl.flatRest ? Qt.rgba(isl.fill.r, isl.fill.g, isl.fill.b, 0) : isl.fill
        clip: true
        ShellGlass { id: islandGlass; materialRole: liveGlass ? "dock" : "regular"; opacity: isl.bar?.lensOpacity ?? Look.glassOpacity; dark: !isl.pal?.light; replaceBase: false; fineEdges: true; on: Look.liquid && !isl.flatRest && !isl.ghost }
        Frame { visible: Look.sq && Look.frameIn > 0 && !isl.flatRest && !isl.ghost }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(m) {
                isl.openInfo(m.button === Qt.RightButton ? "system" : (isl.cfg.island_tab || "today"), true)
            }
            onWheel: function(e) { Vol.nudge(null, Look.notches(e) * 0.04) }
        }

        // ---------- idle face: date + time pill ----------
        Face {
            id: fIdle
            name: "idle"
            width: idleRow.implicitWidth + 30
            height: isl.bh
            Row {
                id: idleRow
                x: Math.round((parent.width - width) / 2)
                y: Math.round((parent.height - height) / 2)
                spacing: 9
                Loader {
                    active: Player.playing
                    visible: active
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: ShapeImage {
                        width: 22; height: 22
                        kind: Look.shape; source: Player.art
                        empty: isl.pal ? isl.pal.container : "#333333"
                        fallbackColor: isl.pal ? isl.pal.inkContainer : "#cccccc"
                        SlowSpin { turn: 360; period: 9000; running: Player.playing && isl.pillMode === "idle" && !Look.lite }
                    }
                }
                // the date (as the bar's Date module) and the time in a pill in your key color
                Text { visible: isl.showDate; anchors.verticalCenter: parent.verticalCenter
                    text: isl.bar ? Qt.locale().dayName(isl.bar.now.getDay(), Locale.ShortFormat) + ", " + isl.bar.two(isl.bar.now.getDate()) + "/" + isl.bar.two(isl.bar.now.getMonth() + 1) : ""
                    color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
                Rectangle { visible: isl.showDate; anchors.verticalCenter: parent.verticalCenter
                    width: tp.implicitWidth + 18; height: isl.bh - 14; radius: Look.sq ? 0 : (height / 2); color: isl.pal ? isl.pal.primary : "#88ff88"
                    Text { id: tp; anchors.centerIn: parent; text: isl.bar ? isl.bar.timeText : ""; color: isl.pal ? isl.pal.inkPrimary : "black"
                        font.family: Fonts.numbers; font.pixelSize: 13; font.weight: Font.DemiBold } }
                Text { visible: !isl.showDate; anchors.verticalCenter: parent.verticalCenter; text: isl.bar ? isl.bar.timeText : ""
                    color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
                Row {
                    visible: isl.cfg.island_weather !== false && isl.wTemp !== ""
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    // a solid weather glyph (Nerd Font), fully in your key color
                    Text { anchors.verticalCenter: parent.verticalCenter; text: isl.wGlyph(isl.wCond); font.family: Fonts.icons; font.pixelSize: 15
                        color: isl.pal ? isl.pal.primary : "white" }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: isl.wTemp.replace(/[CF]$/, ""); color: isl.pal ? isl.pal.dim : "#aaaaaa"
                        font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
                }
                Loader {
                    active: Player.playing
                    visible: active
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: Eq { h: 14; go: isl.pillMode === "idle" }
                }
            }
        }

        // ---------- rec: the screen is being recorded ----------
        Face {
            name: "rec"; width: recRow.implicitWidth + 30; height: isl.bh
            Row {
                id: recRow
                anchors.centerIn: parent
                spacing: 12
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; radius: Look.sq ? 0 : (6); color: "#ff5a5a"
                    SequentialAnimation on opacity { running: isl.visible && !isl.ghost && isl.pillMode === "rec" && Look.motionEnabled && !Look.lite; loops: Animation.Infinite
                        NumberAnimation { to: 0.35; duration: Look.motionDuration(700) } NumberAnimation { to: 1; duration: Look.motionDuration(700) } } }
                Text { anchors.verticalCenter: parent.verticalCenter; text: isl.bar ? isl.bar.recTime : ""
                    color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.numbers; font.pixelSize: 14; font.weight: Font.Medium }
                Item { width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter
                    MIcon { anchors.centerIn: parent; size: 17; name: isl.micMuted ? "mic_off" : "mic"
                        glyph: String.fromCodePoint(isl.micMuted ? 0xF036D : 0xF036C); color: isl.micMuted ? "#ff8a8a" : (isl.pal ? isl.pal.fg : "white") }
                    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: Vol.toggleMic() } }
                Item { width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter
                    Rectangle { anchors.centerIn: parent; width: 13; height: 13; radius: Look.sq ? 0 : (4); color: "transparent"; border.width: 2; border.color: "#ff8a8a" }
                    MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: if (isl.bar?.recOn) ConfigBackend.toggleRecord() } }
            }
        }

        // ---------- volume / mic face (lazy-loaded Canvas: 0 MB idle) ----------
        Face {
            name: isl.mode === "mic" ? "mic" : "volume"
            width: 300
            height: isl.bh
            Loader {
                anchors.fill: parent
                active: isl.mode === "volume" || isl.mode === "mic" || isl.faceNow === "volume" || isl.faceNow === "mic"
                sourceComponent: Row {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 16; spacing: 10
                    Item {
                        width: isl.bh - 10; height: width; anchors.verticalCenter: parent.verticalCenter
                        Blob { anchors.fill: parent; kind: Look.shape; color: isl.pal ? isl.pal.primary : "white" }
                        MIcon {
                            anchors.centerIn: parent; size: 16; filled: true; color: isl.pal ? isl.pal.inkPrimary : "black"
                            name: isl.mode === "mic" ? (Vol.micMuted ? "mic_off" : "mic") : (isl.muted ? "volume_off" : (isl.vol < 0.5 ? "volume_down" : "volume_up"))
                            glyph: ""
                        }
                    }
                    WavyLine {
                        visible: isl.mode !== "mic"
                        width: parent.width - isl.bh - 48; height: 18; anchors.verticalCenter: parent.verticalCenter
                        value: isl.muted ? 0 : Math.min(1, isl.vol); moving: !isl.muted && isl.pillMode === "volume"; seekable: true
                        color: isl.pal ? isl.pal.primary : "white"; track: isl.pal ? isl.pal.track : "#444444"
                        onMoved: function(v) { Vol.set(null, v); isl.show("volume", 1600) }
                    }
                    Text { visible: isl.mode === "mic"; width: parent.width - isl.bh - 48; anchors.verticalCenter: parent.verticalCenter
                        text: isl.micMuted ? Tr.t("Microphone off") : Tr.t("Microphone on"); color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
                    Text {
                        width: 30; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; visible: isl.mode !== "mic"
                        text: isl.muted ? "0" : Math.round(isl.vol * 100); color: isl.pal ? isl.pal.fg : "white"
                        font.family: Fonts.numbers; font.pixelSize: 13; font.weight: Font.Medium
                    }
                }
            }
        }

        // ---------- charge face (lazy-loaded Canvas: 0 MB idle) ----------
        Face {
            id: chgFace
            name: "charge"; width: 340; height: isl.bh
            readonly property bool on: isl.plugged
            readonly property color green: "#9be08f"
            readonly property color tone: on ? green : (isl.bar && isl.bar.battPct <= 15 ? "#ff8a80" : (isl.pal ? isl.pal.primary : "white"))
            readonly property real pct: isl.bar ? isl.bar.battPct : 0
            Loader {
                anchors.fill: parent
                active: isl.mode === "charge" || isl.faceNow === "charge"
                sourceComponent: Row {
                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 16; spacing: 10
                    Item {
                        width: isl.bh - 10; height: width; anchors.verticalCenter: parent.verticalCenter
                        Blob { anchors.fill: parent; kind: Look.shape; color: chgFace.on ? chgFace.green : (isl.pal ? isl.pal.container : "#333333") }
                        MIcon {
                            anchors.centerIn: parent; size: 16; filled: true; glyph: ""
                            name: chgFace.on ? "bolt" : (chgFace.pct <= 15 ? "battery_alert" : "battery_full")
                            color: chgFace.on ? "#0f2a0c" : (isl.pal ? isl.pal.inkContainer : "white")
                        }
                    }
                    Column {
                        width: parent.width - isl.bh - 66; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                        Text { text: chgFace.on ? (chgFace.pct >= 99 ? Tr.t("Fully charged") : Tr.t("Charging")) : Tr.t("On battery")
                            color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
                        Rectangle {
                            width: parent.width; height: 5; radius: Look.sq ? 0 : 2.5; color: isl.pal ? isl.pal.track : "#444444"
                            Rectangle { width: Math.max(height, parent.width * chgFace.pct / 100); height: parent.height; radius: Look.sq ? 0 : 2.5; color: chgFace.tone }
                        }
                    }
                    Text {
                        width: 40; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight
                        text: Math.round(chgFace.pct) + "%"; color: chgFace.on ? chgFace.green : (isl.pal ? isl.pal.fg : "white")
                        font.family: Fonts.numbers; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                }
            }
        }

        // ---------- workspace flash face ----------
        Face {
            name: "ws"
            width: isl.tw
            height: isl.bh
            Row {
                id: wsRow
                anchors.centerIn: parent
                spacing: 7
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Tr.t("Workspace")
                    color: isl.pal ? isl.pal.dim : "#aaaaaa"
                    font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium; rightPadding: 4
                }
                Loader {
                    anchors.verticalCenter: parent.verticalCenter
                    active: isl.bar !== null && isl.pillMode === "ws"
                    sourceComponent: WsStrip { host: isl.bar; h: 24; interactive: false }
                }
            }
        }
    }

    // ---------- Lazy-loaded popup card window (only exists while open!) ----------
    Loader {
        id: cardLoader
        active: isl.cardAlive
        source: "IslandCardWindow.qml"
        onLoaded: {
            item.isl = isl
            item.bar = isl.bar
            item.pal = isl.pal
            item.down = Qt.binding(function() { return isl.down })
            item.screenX = isl.bar ? isl.bar.screenX : 0
            item.screenY = isl.bar ? isl.bar.screenY : 0
            item.screenW = isl.bar ? isl.bar.screenW : 1920
            item.screenH = isl.bar ? isl.bar.screenH : 1080
            item.anchorCenterX = Qt.binding(function() {
                return isl.bar ? (isl.bar.screenX + isl.bar.gap + isl.x + isl.width / 2) : 960
            })
            item.anchorEdgeY = Qt.binding(function() {
                if (!isl.bar) return 48
                return isl.down ? (isl.bar.screenY + isl.bar.gap + isl.bh + 8)
                                : (isl.bar.screenY + isl.bar.screenH - isl.bar.gap - isl.bh - 8)
            })
            item.finishedClosing.connect(function() {
                isl.cardHovered = false
                isl.cardAlive = false
            })
        }
    }

    component Face: Item {
        id: fc
        property string name: ""
        readonly property bool act: isl.faceNow === name
        x: Math.round((parent.width - width) / 2)
        y: isl.down ? 0 : Math.round(parent.height - height)
        opacity: act && parent.width >= width * 0.82 && parent.height >= height * 0.82 ? 1 : 0
        scale: act ? 1 : 0.94
        visible: opacity > 0.01
        enabled: act
        Behavior on opacity {
            enabled: Look.motionEnabled
            SequentialAnimation {
                PauseAnimation { duration: fc.act ? Look.motionDuration(20) : 0 }
                NumberAnimation { target: fc; property: "opacity"; duration: Look.motionDuration(fc.act ? 170 : 60); easing.type: Easing.Linear }
            }
        }
        Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel } }
    }

    // a small equalizer: round bars in your key color that bounce while music plays
    component Eq: Row {
        id: eq
        property int bars: 4
        property real h: 14
        property bool go: true
        spacing: 2.5
        Repeater {
            model: eq.bars
            delegate: Rectangle {
                id: bb
                width: 3.5; radius: Look.sq ? 0 : (2); anchors.verticalCenter: parent.verticalCenter
                color: isl.pal ? isl.pal.primary : "white"
                property real lv: 0.4
                height: Math.max(4, eq.h * lv)
                SequentialAnimation on lv {
                    running: eq.go && eq.visible && Look.motionEnabled && !Look.lite; loops: Animation.Infinite
                    NumberAnimation { to: 1.0; duration: 260 + index * 70; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.3 + (index % 2) * 0.15; duration: 300 + index * 50; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.75; duration: 220 + index * 90; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.35; duration: 280 + index * 40; easing.type: Easing.InOutSine }
                }
            }
        }
    }
}
