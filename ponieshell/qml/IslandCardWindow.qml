import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import PonieShell.Backend 1.0

// Lazy-loaded popup window for DynIsland expanded cards (Today / System / About / Media / Notif).
// Only instantiated when isl.big is true and completely destroyed when closed (0 MB idle).
Window {
    id: win
    property var isl: null
    property var bar: null
    property var pal: null
    property real anchorCenterX: 0
    property real anchorEdgeY: 48
    property bool down: true
    property real screenX: 0
    property real screenY: 0
    property real screenW: 1920
    property real screenH: 1080
    signal finishedClosing()

    readonly property real pad: Look.golden ? Math.max(24, Math.ceil(Look.shadowSize + Math.round(Look.shadowSize * 0.25))) : 24
    readonly property real cw: isl ? isl.cw : 520
    readonly property real ch: isl ? isl.ch : 318
    readonly property bool isOpen: isl ? isl.big : false

    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool | (interactive ? 0 : Qt.WindowDoesNotAcceptFocus)
    color: "transparent"
    visible: isl !== null
    width: Math.round(cw + pad * 2)
    height: Math.round(ch + pad * 2)
    x: Math.round(Math.max(screenX + 8 - pad, Math.min(screenX + screenW - width + pad - 8, anchorCenterX - width / 2)))
    y: Math.round(down ? anchorEdgeY - pad : anchorEdgeY - ch - pad)

    readonly property bool interactive: isl?.sticky ?? false
    onInteractiveChanged: if (interactive) Qt.callLater(activateCard)
    function activateCard() {
        if (interactive) {
            requestActivate()
            keyCatch.forceActiveFocus()
        }
    }

    onClosing: Qt.callLater(unloadClosedWindow)
    function unloadClosedWindow() {
        if (!visible && isl) {
            isl.note = null
            isl.closeCards()
            finishedClosing()
        }
    }
    onActiveChanged: {
        if (!active && isl && isl.sticky) {
            closeDelay.restart()
        }
    }
    Timer {
        id: closeDelay
        interval: 120
        onTriggered: if (!win.active && isl && isl.sticky) isl.closeCards()
    }

    Item {
        id: keyCatch
        focus: true
        anchors.fill: parent
        Keys.onEscapePressed: if (isl) isl.closeCards()
    }

    HoverHandler {
        id: hovC
        onHoveredChanged: if (isl) isl.cardHovered = hovered
    }

    Shadow {
        anchors.fill: card
        radius: Look.sq ? 0 : card.radius
        on: Look.shadows && Look.shadowBar
        opacity: card.opacity
        size: Look.shadowSize
        strength: Look.shadowStrength
    }

    Rectangle {
        id: card
        ShellGlass { materialRole: "menu"; dark: Look.macMode ? !Look.macLight : !Look.golden || !win.pal?.light }
        Frame { }
        property real t: win.isOpen ? 1 : 0
        Component.onCompleted: {
            t = 0
            t = Qt.binding(function() { return win.isOpen ? 1 : 0 })
        }
        function finishIfClosed() {
            if (!win.isOpen && t < 0.01) win.finishedClosing()
        }
        onTChanged: if (t < 0.01 && !win.isOpen) Qt.callLater(finishIfClosed)
        Connections {
            target: win
            function onIsOpenChanged() { if (!win.isOpen) Qt.callLater(card.finishIfClosed) }
        }
        Behavior on t {
            enabled: Look.motionEnabled
            NumberAnimation {
                duration: Look.motionDuration(win.isOpen ? (Look.lite ? 340 : 620) : 280)
                easing.type: win.isOpen ? (Look.liquid ? Easing.OutCubic : Easing.OutBack) : Easing.InOutCubic
                easing.overshoot: Look.lite ? 0 : 0.9
            }
        }
        readonly property real tc: Math.max(0, t)
        readonly property real bh: isl ? isl.bh : 32
        readonly property real startW: isl ? Math.max(isl.bh, isl.width) : 200
        width: Math.max(bh, startW + (win.cw - startW) * tc)
        height: Math.max(bh * 0.6, bh + (win.ch - bh) * tc)
        x: Math.round((win.width - width) / 2)
        y: win.down ? win.pad : Math.round(win.height - win.pad - height)
        radius: Look.sq ? 0 : Math.min(height / 2, bh / 2 + (30 - bh / 2) * Math.min(1, tc))
        color: isl ? isl.fill : Look.macMode ? Look.macSurface : "#1a1a1a"
        opacity: t < 0.02 ? 0 : Math.min(1, t * 4)
        clip: true

        Loader {
            anchors.fill: parent
            active: win.isl !== null && win.isl.cardMode === "info"
            sourceComponent: Component {
                // ---------- the tabbed info card (Today / System / About) ----------
                Item {
                    id: fInfo
                    readonly property bool act: isl !== null && isl.big && isl.cardMode === "info"
                    readonly property var pp: win.pal
                    width: 520
                    height: isl.infoHeight
                    x: Math.round((parent.width - width) / 2)
                    y: win.down ? 0 : Math.round(parent.height - height)
                    opacity: act && parent.width >= width * 0.82 && parent.height >= height * 0.82 ? 1 : 0
                    scale: act ? 1 : 0.94
                    visible: opacity > 0.01
                    Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(fInfo.act ? 170 : 60) } }
                    Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel } }

                    // Tab selector pill
                    Item {
                        id: tabs
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 14
                        width: tabRow.width + 8
                        height: 38
                        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (height / 2); color: fInfo.pp ? fInfo.pp.card : Look.macMode ? Look.macCard : "#222222" }
                        Rectangle {
                            id: tabPill
                            readonly property Item cur: isl.infoTab === "audio" ? tAudio : isl && isl.infoTab === "system" ? tSys : (isl && isl.infoTab === "about" ? tAbout : tToday)
                            x: 4 + cur.x; y: 4; width: cur.width; height: parent.height - 8; radius: Look.sq ? 0 : (height / 2)
                            color: fInfo.pp ? fInfo.pp.primary : "white"
                            Behavior on x { enabled: Look.motionEnabled; SpringAnimation { spring: 4; damping: Look.liquid ? 1 : 0.4; epsilon: 0.3 } }
                            Behavior on width { enabled: Look.motionEnabled; SpringAnimation { spring: 4; damping: Look.liquid ? 1 : 0.4; epsilon: 0.3 } }
                        }
                        Row {
                            id: tabRow
                            x: 4; y: 4; height: parent.height - 8
                            Tab { id: tToday; label: Tr.t("Today"); icon: "calendar_today"; on: isl && isl.infoTab === "today"; onHit: if (isl) isl.infoTab = "today" }
                            Tab { id: tSys; label: Tr.t("System"); icon: "memory"; on: isl && isl.infoTab === "system"; onHit: if (isl) isl.infoTab = "system" }
                            Tab { id: tAbout; label: Tr.t("About"); icon: "info"; on: isl && isl.infoTab === "about"; onHit: if (isl) isl.infoTab = "about" }
                            Tab { id: tAudio; label: Tr.t("Audio"); icon: "graphic_eq"; on: isl.infoTab === "audio"; onHit: isl.infoTab = "audio" }
                        }
                    }

                    Flickable {
                        id: audioView
                        x: 26; y: 66; width: parent.width - 48; height: parent.height - y - 14
                        visible: isl.infoTab === "audio"
                        contentHeight: audioLoader.height
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        Controls.ScrollBar.vertical: Controls.ScrollBar { }
                        Binding {
                            target: win.isl
                            property: "audioHeight"
                            value: audioView.y + 18 + audioLoader.height
                        }
                        onVisibleChanged: if (!visible) contentY = 0

                        Loader {
                            id: audioLoader
                            width: audioView.width - 8
                            active: (fInfo.act || fInfo.visible) && isl.infoTab === "audio"
                            sourceComponent: Column {
                                spacing: 8
                                AudioPlayer { width: parent.width; pal: fInfo.pp }
                                AudioMixer { width: parent.width; pal: fInfo.pp }
                            }
                        }
                    }

                    // ---------- Today tab ----------
                    Item {
                        id: today
                        x: 0; y: 62; width: parent.width; height: parent.height - 62
                        opacity: isl && isl.infoTab === "today" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220) } }
                        transform: Translate { x: isl && isl.infoTab === "today" ? 0 : -24; Behavior on x { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel } } }
                        property int monthOffset: 0
                        Loader {
                            anchors.fill: parent
                            active: parent.visible
                            sourceComponent: Item {
                                id: dayContent
                                property var now: new Date()
                                Timer { interval: 30000; running: fInfo.act; repeat: true; triggeredOnStart: true; onTriggered: dayContent.now = new Date() }

                                Column {
                                    x: 22; y: 4; width: 228; spacing: 2
                                    Text { text: Tr.day(dayContent.now.getDay()); color: fInfo.pp ? fInfo.pp.primary : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.DemiBold }
                                    Text { text: dayContent.now.getDate() + " " + Tr.month(dayContent.now.getMonth(), true); color: fInfo.pp ? fInfo.pp.fg : "white"; font.family: Fonts.main; font.pixelSize: 26; font.weight: Font.DemiBold }
                                }

                                Item {
                                    x: 22; y: 74; width: 228; height: 72
                                    Item { id: wIc; width: 66; height: 66; anchors.verticalCenter: parent.verticalCenter
                                        Blob { anchors.fill: parent; kind: Look.macMode ? "circle" : Look.shape; color: fInfo.pp ? fInfo.pp.container : Look.macMode ? Look.macCard : "#333333"
                                            SlowSpin { turn: 360; period: 40000; running: !Look.macMode && fInfo.act && !Look.lite } }
                                        Text { anchors.centerIn: parent; text: isl.wGlyph(isl.wCond); font.family: Fonts.icons; font.pixelSize: 30; color: Look.macMode ? Look.macInk : fInfo.pp ? fInfo.pp.inkContainer : "white" } }
                                    Column {
                                        anchors.left: wIc.right; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                        width: parent.width - 80
                                        Text { text: isl.wTemp !== "" ? isl.wTemp : "--"; color: fInfo.pp ? fInfo.pp.fg : "white"; font.family: Fonts.main; font.pixelSize: 26; font.weight: Font.DemiBold }
                                        Text { width: parent.width; elide: Text.ElideRight; text: isl.wCond !== "" ? isl.wCond : Tr.t("No weather yet"); color: fInfo.pp ? fInfo.pp.fg : "white"; font.family: Fonts.main; font.pixelSize: 13 }
                                        Text { width: parent.width; elide: Text.ElideRight; visible: text !== ""; text: isl.wPlace; color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 11 }
                                    }
                                }
                                readonly property real dayFrac: (now.getHours() * 60 + now.getMinutes()) / 1440
                                Text { x: 22; y: 170; text: Tr.t("Day"); color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 12 }
                                Text { x: 250 - width; y: 170; text: Math.round(dayContent.dayFrac * 100) + "%"; color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 12 }
                                WavyLine {
                                    x: 22; y: 190; width: 228; height: 20; value: dayContent.dayFrac; moving: fInfo.act
                                    color: fInfo.pp ? fInfo.pp.primary : "white"; track: fInfo.pp ? fInfo.pp.track : "#444444"
                                }

                                // Right: Month calendar (Monday first)
                                Item {
                                    id: cal
                                    x: 270; y: 0; width: 230; height: parent.height - 10
                                    readonly property int off: today.monthOffset
                                    readonly property var first: new Date(dayContent.now.getFullYear(), dayContent.now.getMonth() + off, 1)
                                    readonly property int lead: (first.getDay() + 6) % 7
                                    readonly property int count: new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
                                    Text {
                                        x: 4; y: 4
                                        text: Tr.month(cal.first.getMonth()) + " " + cal.first.getFullYear()
                                        color: fInfo.pp ? fInfo.pp.fg : "white"
                                        font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold
                                    }
                                    Row {
                                        anchors.right: parent.right; y: 0; spacing: 2
                                        Btn { width: 28; height: 28; icon: "chevron_left"; onHit: today.monthOffset-- }
                                        Btn { width: 28; height: 28; icon: "chevron_right"; onHit: today.monthOffset++ }
                                    }
                                    Grid {
                                        id: grid
                                        y: 34; columns: 7; columnSpacing: 0; rowSpacing: 0
                                        readonly property real cw: cal.width / 7
                                        Repeater {
                                            model: Tr.week(true)
                                            delegate: Text {
                                                width: grid.cw; height: 22; horizontalAlignment: Text.AlignHCenter; text: modelData
                                                color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 11; font.weight: Font.Medium
                                            }
                                        }
                                        Repeater {
                                            model: 42
                                            delegate: Item {
                                                readonly property int d: index - cal.lead + 1
                                                readonly property bool inMonth: d >= 1 && d <= cal.count
                                                readonly property bool isToday: inMonth && cal.off === 0 && d === dayContent.now.getDate()
                                                width: grid.cw; height: 27
                                                visible: index < 35 || cal.lead + cal.count > 35
                                                Blob {
                                                    anchors.centerIn: parent; width: 26; height: 26; visible: parent.isToday; kind: Look.shape
                                                    color: fInfo.pp ? fInfo.pp.primary : "white"
                                                }
                                                Text {
                                                    anchors.centerIn: parent; visible: parent.inMonth; text: parent.d
                                                    color: parent.isToday ? (fInfo.pp ? fInfo.pp.inkPrimary : "black") : (fInfo.pp ? fInfo.pp.fg : "white")
                                                    font.family: Fonts.main; font.pixelSize: 12; font.weight: parent.isToday ? Font.Bold : Font.Normal
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---------- System tab ----------
                    Item {
                        id: sys
                        x: 0; y: 62; width: parent.width; height: parent.height - 62
                        opacity: isl && isl.infoTab === "system" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220) } }
                        transform: Translate { x: isl && isl.infoTab === "system" ? 0 : 24; Behavior on x { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel } } }
                        Loader {
                            anchors.fill: parent
                            active: parent.visible
                            sourceComponent: Item {
                                id: sysContent
                                // bin/rice-dashboard stats @ f311fd2. No GPU wakeups outside this tab.
                                Timer {
                                    interval: 1500; repeat: true
                                    running: sysContent.visible && !!isl && isl.cardWant === "info" && isl.infoTab === "system"
                                    onTriggered: StatsBackend.sampleGpu()
                                }
                                readonly property var st: StatsBackend.stats
                                readonly property var disk: st.disks && st.disks.length > 0 ? st.disks[0] : null
                                function gb(b) { return b >= 1073741824 ? (b / 1073741824).toFixed(b >= 107374182400 ? 0 : 1) + " GB" : Math.round(b / 1048576) + " MB" }
                                function upText(sec) { const h = Math.floor(sec / 3600), m = Math.floor(sec / 60) % 60; return (h > 0 ? h + " h " : "") + m + " min" }

                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter; y: 6
                                    spacing: 26
                                    Ring { label: "CPU"; value: sysContent.st.cpu && sysContent.st.cpu.usage !== undefined && sysContent.st.cpu.usage !== null ? Number(sysContent.st.cpu.usage) / 100 : 0; temp: sysContent.st.cpu ? sysContent.st.cpu.temp : null }
                                    Ring {
                                        readonly property bool hasGpu: sysContent.st.gpu !== undefined && sysContent.st.gpu !== null && sysContent.st.gpu.usage !== null && sysContent.st.gpu.usage !== undefined
                                        label: "GPU"; value: hasGpu ? Number(sysContent.st.gpu.usage) / 100 : 0; none: !hasGpu
                                        temp: sysContent.st.gpu?.temp ?? null
                                        visible: hasGpu || temp !== null
                                    }
                                    Ring { label: "RAM"; value: sysContent.st.mem && sysContent.st.mem.pct !== undefined ? Number(sysContent.st.mem.pct) / 100 : 0; sub: sysContent.st.mem ? sysContent.gb(sysContent.st.mem.used) + " / " + sysContent.gb(sysContent.st.mem.total) : "" }
                                }
                                Text { x: 32; y: 166; text: Tr.t("Disk  ") + (sysContent.disk ? sysContent.disk.mount : "C:"); color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 12 }
                                Text { x: parent.width - 32 - width; y: 166; text: sysContent.disk ? sysContent.gb(sysContent.disk.used) + " / " + sysContent.gb(sysContent.disk.total) : ""
                                    color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 12 }
                                WavyLine { x: 32; y: 186; width: parent.width - 64; height: 20; value: sysContent.disk ? sysContent.disk.pct / 100 : 0; moving: false
                                    color: fInfo.pp ? fInfo.pp.primary : "white"; track: fInfo.pp ? fInfo.pp.track : "#444444" }
                                Text { x: 32; y: 216; text: sysContent.st.uptime ? Tr.t("Up ") + sysContent.upText(sysContent.st.uptime) : ""; color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 11 }
                            }
                        }
                    }

                    // ---------- About tab ----------
                    Item {
                        id: ab
                        x: 0; y: 62; width: parent.width; height: parent.height - 62
                        opacity: isl && isl.infoTab === "about" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220) } }
                        transform: Translate { x: isl && isl.infoTab === "about" ? 0 : 24; Behavior on x { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel } } }
                        Loader {
                            anchors.fill: parent
                            active: parent.visible
                            sourceComponent: Item {
                                Item {
                                    id: osIc; x: 28; y: 14; width: 96; height: 96
                                    Blob {
                                        anchors.fill: parent; kind: Look.shape; color: fInfo.pp ? fInfo.pp.primary : "white"
                                        SlowSpin { turn: 360; period: 36000; running: ab.visible && !Look.lite }
                                    }
                                    BlackHoleMark { anchors.centerIn: parent; size: 68; extras: false; running: ab.visible && !Look.lite }
                                }
                                Column {
                                    x: 142; y: 24; width: parent.width - 166; spacing: 4
                                    Text { text: Tr.t("Your system"); color: fInfo.pp ? fInfo.pp.primary : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    Text { width: parent.width; elide: Text.ElideRight; text: ConfigBackend.osName; color: fInfo.pp ? fInfo.pp.fg : "white"; font.family: Fonts.main; font.pixelSize: 22; font.weight: Font.DemiBold }
                                    Text { width: parent.width; elide: Text.ElideRight; text: "PonieShell · Qt6 Quick + Komorebi"; color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 13 }
                                }
                                Rectangle {
                                    x: 24; y: 136; width: parent.width - 48; height: 84; radius: Look.sq ? 0 : 22
                                    color: fInfo.pp ? fInfo.pp.card : Look.macMode ? Look.macCard : "#222222"
                                    Column {
                                        x: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                                        Text { text: Tr.t("DarkShadow Settings"); color: fInfo.pp ? fInfo.pp.fg : "white"; font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.DemiBold }
                                        Text { text: "PonieShadowShell @ f311fd2"; color: fInfo.pp ? fInfo.pp.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 12 }
                                    }
                                    Rectangle {
                                        anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                                        width: sbt.implicitWidth + 32; height: 38; radius: Look.sq ? 0 : (sbm.pressed ? 12 : 19)
                                        color: fInfo.pp ? fInfo.pp.primary : "white"
                                        Text { id: sbt; anchors.centerIn: parent; text: Tr.t("Open Settings"); color: fInfo.pp ? fInfo.pp.inkPrimary : "black"; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        MouseArea { id: sbm; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (isl) isl.closeCards(); ConfigBackend.openSettings("bar") } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---------- a notification ----------
        Loader {
            anchors.fill: parent
            active: win.isl !== null && win.isl.cardMode === "notif"
            sourceComponent: Face {
                name: "notif"; inCard: true; width: 440; height: 96
                readonly property var n: isl.note
                Item {
                    id: nIc
                    x: 16; y: 16; width: 46; height: 46
                    Blob { anchors.fill: parent; kind: Look.macMode ? "circle" : Look.shape; color: isl.pal ? isl.pal.container : Look.macMode ? Look.macCard : "#333333"
                        SlowSpin { turn: 360; period: 24000; running: !Look.macMode && isl.big && isl.cardMode === "notif" && !Look.lite } }
                    Image { id: nImg; anchors.centerIn: parent; width: 24; height: 24; sourceSize.width: 48; sourceSize.height: 48
                        source: isl.note?.appIcon ?? ""
                        asynchronous: true; visible: status === Image.Ready && sourceSize.width > 1 }
                    MIcon { anchors.centerIn: parent; size: 20; filled: true; name: "notifications"; glyph: ""; visible: !nImg.visible
                        color: Look.macMode ? Look.macInk : isl.pal ? isl.pal.inkContainer : "white" }
                }
                Column {
                    x: 74; y: 14; width: parent.width - 74 - 46; spacing: 2
                    Text { text: isl.note ? (isl.note.appName || "Notification") : ""; color: isl.pal ? isl.pal.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 11 }
                    Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: isl.note ? (isl.note.summary || "") : ""
                        color: isl.pal ? isl.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; elide: Text.ElideRight; maximumLineCount: 1; textFormat: Text.PlainText
                        text: isl.note ? String(isl.note.body || "").replace(/<[^>]*>/g, "") : ""; color: isl.pal ? isl.pal.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 12 }
                }
                // how long it stays, as a wave that runs out
                WavyLine { x: 74; y: parent.height - 22; width: parent.width - 74 - 20; height: 14
                    value: isl.noteLeft; handle: false; moving: true; thick: 3
                    color: isl.pal ? isl.pal.primary : "white"; track: isl.pal ? isl.pal.track : "#444444" }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { isl.note = null; isl.nf.history = true } }
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: 10; y: 10; width: 28; height: 28; radius: Look.sq ? 0 : (14)
                    color: xm.containsMouse ? (Look.macMode ? Look.macHover : isl.pal ? isl.pal.cardHi : "#444444") : "transparent"
                    MIcon { anchors.centerIn: parent; size: 15; name: "close"; glyph: ""; color: isl.pal ? isl.pal.dim : "#aaaaaa" }
                    MouseArea { id: xm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (isl.note && isl.nf) isl.nf.dismiss(isl.note); isl.note = null } }
                }
            }

        }
        // ---------- the player ----------
        Loader {
            anchors.fill: parent
            active: win.isl !== null && win.isl.cardMode === "media"
            sourceComponent: Face {
                name: "media"; inCard: true; width: 470; height: 184
                ShapeImage {
                    x: 16; y: 16; width: 78; height: 78
                    kind: Look.shape; source: Player.art
                    empty: isl.pal ? isl.pal.container : Look.macMode ? Look.macCard : "#333333"; fallbackColor: Look.macMode ? Look.macInk : isl.pal ? isl.pal.inkContainer : "#cccccc"
                }
                Column {
                    x: 110; y: 18; width: parent.width - 110 - 70; spacing: 3
                    Text { text: (Player.p && Player.p.identity ? Player.p.identity : Tr.t("Music")).toUpperCase(); color: isl.pal ? isl.pal.primary : "#aaaaaa"
                        font.family: Fonts.main; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 1.2 }
                    Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: Player.title; color: isl.pal ? isl.pal.fg : "white"
                        font.family: Fonts.main; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text { width: parent.width; elide: Text.ElideRight; text: Player.artist; color: isl.pal ? isl.pal.dim : "#aaaaaa"; font.family: Fonts.main; font.pixelSize: 13 }
                }
                // a wave that moves while it plays
                Eq { x: parent.width - 58; y: 22; h: 22; bars: 5; go: isl.big && Player.playing && isl.cardMode === "media" }
                Text { x: 16; y: 110; width: 38; text: Player.clock(Player.pos); color: isl.pal ? isl.pal.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 11 }
                WavyLine {
                    x: 56; y: 105; width: parent.width - 112; height: 22
                    value: Player.frac; moving: Player.playing; seekable: true
                    color: isl.pal ? isl.pal.primary : "white"; track: isl.pal ? isl.pal.track : "#444444"
                    onMoved: function(v) { Player.seekTo(v) }
                }
                Text { x: parent.width - 52; y: 110; width: 38; horizontalAlignment: Text.AlignRight
                    text: Player.length > 0 ? "-" + Player.clock(Player.length - Player.pos) : ""; color: isl.pal ? isl.pal.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 11 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 134
                    spacing: 22
                    Btn { icon: "skip_previous"; onHit: Player.prev() }
                    // play / pause: your shape while it plays, a circle while it waits; pressing squeezes it
                    Item {
                        width: 40; height: 40; anchors.verticalCenter: parent.verticalCenter
                        Blob { anchors.fill: parent; kind: Player.playing ? Look.shape : "circle"; color: isl.pal ? isl.pal.primary : "white"
                            scale: pm.pressed ? 0.86 : (pm.containsMouse ? 1.06 : 1)
                            Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(220); easing.type: Easing.OutBack } }
                            SlowSpin { turn: 360; period: 12000; running: Player.playing && isl.big && isl.cardMode === "media" && !Look.lite } }
                        MIcon { anchors.centerIn: parent; size: 20; filled: true; name: Player.playing ? "pause" : "play_arrow"; glyph: ""
                            color: isl.pal ? isl.pal.inkPrimary : "black" }
                        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Player.toggle() }
                    }
                    Btn { icon: "skip_next"; onHit: Player.next() }
                }
                Btn {
                    x: parent.width - width - 14; y: 136
                    icon: "graphic_eq"
                    Accessible.name: Tr.t("Audio")
                    onHit: isl.openInfo("audio", false)
                }
            }
        }
    }

    // one face of the island: it shows when its mode is on, after the shape has begun to grow
    component Face: Item {
        id: fc
        property string name: ""
        property bool inCard: false
        readonly property bool act: inCard ? (isl.big && isl.cardMode === name) : isl.faceNow === name
        x: Math.round((parent.width - width) / 2)
        y: isl.down ? 0 : Math.round(parent.height - height)
        // it comes in once the shape has (nearly) grown to it, so it is never seen cut
        opacity: act && card.width >= width * 0.82 && card.height >= height * 0.82 ? 1 : 0
        scale: act ? 1 : 0.94
        visible: opacity > 0.01
        enabled: act
        // the old face leaves first, then the new one comes in (they never show on top of each other)
        Behavior on opacity { enabled: Look.motionEnabled; SequentialAnimation {
            PauseAnimation { duration: fc.act ? Look.motionDuration(20) : 0 }
            NumberAnimation { target: fc; property: "opacity"; duration: Look.motionDuration(fc.act ? 170 : 60); easing.type: Easing.Linear } } }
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

    component Tab: Item {
        id: tb
        property string label: ""
        property string icon: ""
        property bool on: false
        signal hit()
        width: visible ? tr.implicitWidth + 28 : 0; height: parent ? parent.height : 30
        Rectangle {
            anchors.fill: parent; radius: Look.sq ? 0 : height / 2
            visible: Look.macMode && !tb.on && tabMouse.containsMouse
            color: Look.macHover
        }
        Row {
            id: tr; anchors.centerIn: parent; spacing: 6
            MIcon { anchors.verticalCenter: parent.verticalCenter; size: 16; filled: tb.on; name: tb.icon; glyph: ""
                color: tb.on ? (win.pal ? win.pal.inkPrimary : "black") : (win.pal ? win.pal.fg : "white") }
            Text { anchors.verticalCenter: parent.verticalCenter; text: tb.label; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium
                color: tb.on ? (win.pal ? win.pal.inkPrimary : "black") : (win.pal ? win.pal.fg : "white")
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(200) } } }
        }
        MouseArea { id: tabMouse; hoverEnabled: Look.macMode; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tb.hit() }
    }

    component Ring: Item {
        id: rg
        property string label: ""
        property real value: 0
        property var temp: null
        property string sub: ""
        property bool none: false
        width: 120; height: 150
        Behavior on value { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(600); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
        Item {
            width: 104; height: 104; anchors.horizontalCenter: parent.horizontalCenter
            WavyArc { anchors.fill: parent; value: rg.none ? 0 : rg.value; moving: true; thick: Math.max(4, Look.waveThick)
                color: rg.value > 0.85 ? "#ffb4ab" : (win.pal ? win.pal.primary : "white"); track: win.pal ? win.pal.track : "#444444" }
            Column {
                anchors.centerIn: parent; spacing: 0
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: rg.none ? "--" : Math.round(rg.value * 100) + "%"
                    color: win.pal ? win.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 20; font.weight: Font.DemiBold }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: rg.temp !== null && rg.temp !== undefined ? rg.temp + "°" : ""
                    visible: text !== ""; color: win.pal ? win.pal.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 11 }
            }
        }
        Column {
            y: 110; anchors.horizontalCenter: parent.horizontalCenter; spacing: 1
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: rg.label; color: win.pal ? win.pal.fg : "white"; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: rg.sub; visible: text !== ""; color: win.pal ? win.pal.dim : "#aaaaaa"; font.family: Fonts.numbers; font.pixelSize: 10 }
        }
    }

    component Btn: Item {
        id: bt
        property string icon: ""
        signal hit()
        width: 34; height: 34
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (width / 2); color: win.pal ? win.pal.fg : "white"; opacity: bm.containsMouse ? 0.1 : 0
            Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140) } } }
        MIcon { anchors.centerIn: parent; size: 20; filled: true; name: bt.icon; glyph: ""; color: win.pal ? win.pal.fg : "white" }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bt.hit() }
    }
}
