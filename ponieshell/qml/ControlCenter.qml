import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import PonieShell.Backend 1.0
import QtQuick.Window

// The control center (the bell on the bar, SUPER + N).
// Control: brightness, volume and microphone, Wi-Fi and Bluetooth, quick switches, the music and your notifications.
// Audio: playback, the output device, and the app mixer.
// Overview: the time, a calendar, the weather and how busy the computer is.
// It reads anything only while it is open.
Window {
    required property var host
    readonly property bool overviewActive: open && tab === "overview"
    signal finished()
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    width: Math.min(host.screenW, 440 + 24 + Math.max(Look.shadowSize, 64) +
                    (controls.galleryOpen ? 380 + 12 : 0))
    height: host.screenH
    x: host.screenX + host.screenW - width
    y: host.screenY
    function activatePanel() { if (open) requestActivate() }
    onVisibleChanged: {
        if (visible) Qt.callLater(activatePanel)
        else finished()
    }
    onClosing: open = false
    onActiveChanged: if (!active) open = false
    Component.onCompleted: open = true
    id: cc
    property var nf: null                      // Notifs.qml
    // V5.03: the notifications in groups (one per app, the app with the newest first); the groups you opened
    property var openGroups: ({})
    readonly property var groups: {
        if (!nf || !nf.shellMode) return []
        const l = nf.list.slice().reverse()
        const by = Object.create(null), out = []
        for (const n of l) {
            const a = String(n.appName || "") || Tr.t("Other")
            if (!by[a]) { by[a] = { app: a, items: [] }; out.push(by[a]) }
            by[a].items.push(n)
        }
        return out
    }
    property bool open: false
    property string tab: "control"
    property bool atNotifications: false
    function showSection(notifications) {
        if (controls.editing) return
        tab = "control"
        atNotifications = notifications
        Qt.callLater(positionSection)
    }
    function positionSection() {
        if (!open || tab !== "control" || controls.editing) return
        fl.cancelFlick()
        fl.contentY = atNotifications ? Math.min(notificationHeader.y, Math.max(0, ctl.implicitHeight - fl.height)) : 0
    }
    property real t: 0
    readonly property bool motionEnabled: Look.motionEnabled
    readonly property real opacityProgress: Math.max(0, Math.min(1, t))
    NumberAnimation { id: panelAnim; target: cc; property: "t" }
    // Control <-> Overview: Material 3 shared axis (the old one slides out and fades, the new one comes in)
    property real tabT: 0
    onTabChanged: {
        fl.contentY = 0
        tabAnim.stop()
        tabAnim.to = tab === "overview" ? 1 : 0
        if (motionEnabled) tabAnim.start()
        else tabT = tabAnim.to
    }
    NumberAnimation { id: tabAnim; target: cc; property: "tabT"; duration: Look.motionDuration(520); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph }
    onOpenChanged: {
        if (!open) atNotifications = false
        panelAnim.stop()
        const target = open ? 1 : 0
        if (motionEnabled) {
            const transition = open ? Look.panelMotion?.opening : Look.panelMotion?.closing
            const curve = transition?.curve
            panelAnim.to = target
            panelAnim.duration = transition?.duration ?? (open ? (Look.lite ? 280 : 520) : 200)
            panelAnim.easing.type = curve?.length === 0 ? Easing.OutExpo : Easing.BezierSpline
            if (curve?.length !== 0) panelAnim.easing.bezierCurve = curve ?? (open ? Look.decel : Look.accel)
            panelAnim.start()
        } else {
            t = target
        }
        if (open) { NotificationBackend.refresh(); refresh() }
    }

    // ---------- colors: Settings > Notifications > Theme and Transparency ----------
    NPal { id: pal; theme: cc.nf?.theme ?? "shell"; alpha: cc.nf?.ccAlpha ?? 0.8 }
    readonly property color primary: pal.primary
    readonly property color inkPrimary: pal.inkPrimary
    readonly property color container: pal.container
    readonly property color inkContainer: pal.inkContainer
    readonly property color surface: pal.surface
    readonly property color card: pal.card
    readonly property color cardHi: pal.cardHi
    readonly property color fg: pal.fg
    readonly property color dim: pal.dim

    // ---------- data ----------
    readonly property var sv: PowerBackend.controls
    readonly property string ssid: sv.ssid ?? ""
    readonly property string btDev: ""
    readonly property int bright: sv.bright
    property var now: new Date()
    readonly property var st: StatsBackend.stats.bar
    readonly property bool outputMuted: Vol.muted
    readonly property bool micMuted: Vol.micMuted
    function refresh() { PowerBackend.refreshControls(); now = new Date() }
    Timer { interval: 4000; running: cc.open; repeat: true; onTriggered: cc.refresh() }
    Timer { interval: 1000; running: cc.open; repeat: true; onTriggered: cc.now = new Date() }
    Timer { id: again; interval: 900; onTriggered: cc.refresh() }
    readonly property string profile: sv.profile || ""
    readonly property var powerModes: [
        { key: "power-saver", label: Tr.t("Power saver"), icon: "eco" },
        { key: "balanced", label: Tr.t("Balanced"), icon: "balance" },
        { key: "performance", label: Tr.t("Performance"), icon: "bolt" }
    ].filter(mode => (sv.profiles || []).includes(mode.key))
    readonly property var currentPowerMode: powerModes.find(mode => mode.key === profile)
    readonly property var controlStates: ({
        brightness: { available: bright >= 0, level: Math.max(0, bright) / 100 },
        volume: { available: AudioBackend.hasOutput, icon: outputMuted ? "volume_off" : "volume_up", glyph: outputMuted ? "󰖁" : "󰕾",
                  muted: outputMuted, level: Vol.level, canMute: true },
        mic: { available: AudioBackend.hasMic, icon: micMuted ? "mic_off" : "mic", glyph: micMuted ? "󰍭" : "󰍬",
               muted: micMuted, level: AudioBackend.micVolume, canMute: true },
        muteMic: { available: AudioBackend.hasMic, on: micMuted, sub: Tr.t(micMuted ? "Muted" : "Unmuted") },
        output: { sub: AudioBackend.hasOutput ? Tr.t("Default output") : Tr.t("No audio output") },
        wifi: { available: sv.wifi !== undefined, on: sv.wifi === true, label: sv.wifi === true && ssid ? ssid : Tr.t("Wi-Fi"),
                sub: sv.wifi === true ? Tr.t(ssid ? "Connected" : "On") : Tr.t("Off") },
        bluetooth: { available: sv.bluetooth !== undefined, on: sv.bluetooth === true, label: btDev || Tr.t("Bluetooth"),
                     sub: sv.bluetooth === true ? Tr.t(btDev ? "Connected" : "On") : Tr.t("Off") },
        dnd: { on: nf && nf.shellMode ? nf.dnd : sv.dnd === true,
               sub: Tr.t((nf && nf.shellMode ? nf.dnd : sv.dnd === true) ? "On" : "Off") },
        awake: { on: sv.awake, sub: Tr.t(sv.awake ? "On" : "Off") },
        nightlight: { available: false }, airplane: { available: false },
        record: { available: typeof ConfigBackend.toggleRecord === "function", on: host.recOn,
                  label: host.recOn ? host.recTime : Tr.t("Record"), compactLabel: host.recOn ? host.recTime : "",
                  sub: host.recOn ? Tr.t("Stop recording") : "", icon: host.recOn ? "stop_circle" : "radio_button_checked" },
        profile: { available: powerModes.length > 0, icon: currentPowerMode?.icon || "balance",
                   sub: currentPowerMode?.label || "", modes: powerModes, current: profile },
        clipboard: { available: false },
        media: { available: Player.has },
    })
    function activateControl(key) {
        switch (key) {
        case "wifi": case "bluetooth":
            PowerBackend.setRadio(key, !sv[key]); again.restart(); break
        case "dnd": ConfigBackend.setDnd(!nf.dnd); break
        case "awake": PowerBackend.keepAwake(!sv.awake); break
        case "volume": Vol.toggleMute(); break
        case "mic": case "muteMic": Vol.toggleMic(); break
        case "screenshot": open = false; ConfigBackend.captureRegion(); break
        case "record":
            if (host.recOn) ConfigBackend.toggleRecord()
            else { open = false; ConfigBackend.runAction("record") }
            break
        case "terminal": open = false; ConfigBackend.openTerminal(); break
        }
    }
    function adjustControl(key, value) {
        if (key === "volume") Vol.set(null, value)
        else if (key === "mic" && AudioBackend.hasMic) {
            AudioBackend.setMute(true, false)
            AudioBackend.setMicVolume(value)
        } else if (key === "brightness")
            PowerBackend.setBrightness(Math.max(1, Math.round(value * 100)))
    }
    function openDetails(key) {
        const anchor = panel.mapToItem(cc.contentItem, panel.width / 2, 0)
        open = false
        host.showWireless(key, Math.round(cc.x - host.screenX + anchor.x))
    }

    // ---------- the window ----------
    visible: open || (t > 0.01 && !closeT.done)
    // if the closing animation ever stalls (the compositor sent no frames for a moment), it still goes away
    PanelCloseTimer { id: closeT; panelOpen: open; interval: 600 }
    color: "transparent"
    MouseArea { anchors.fill: parent; onClicked: cc.open = false }
    Shortcut {
        sequence: "Escape"
        enabled: cc.open
        onActivated: {
            if (galleryLoader.item?.dragKey) galleryLoader.item.clearDrag(false)
            else if (!controls.goBack()) cc.open = false
        }
    }

    Component {
        id: largePlayer
        Rectangle {
            id: musicCard
            radius: Look.sq ? 0 : 28; color: cc.card
            visible: Player.has
            // the one Player ticks while this card is out
            Instantiator { model: cc.open && cc.tab === "control" && musicCard.visible ? 1 : 0
                           delegate: QtObject { Component.onCompleted: Player.hold(); Component.onDestruction: Player.release() } }
            Item {
                id: art
                x: 12; anchors.verticalCenter: parent.verticalCenter
                width: Math.min(152, parent.width * 0.39); height: width
                WavyArc {
                    anchors.fill: parent
                    value: Player.frac
                    moving: Player.playing && cc.open
                    color: cc.primary
                    track: pal.track
                }
                ShapeImage { anchors.centerIn: parent; width: parent.width * 0.775; height: width; kind: Look.shape; source: Player.art; empty: cc.cardHi
                    SlowSpin { turn: 360; period: 24000; running: cc.open && Player.playing && !Look.lite } }
            }
            Column {
                x: art.x + art.width + 12; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - 14
                spacing: 4
                Text { width: parent.width; elide: Text.ElideRight; text: Player.title; color: cc.fg; font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; text: Player.artist; color: cc.dim; font.family: Fonts.main; font.pixelSize: 12; visible: text !== "" }
                WavyLine {
                    width: parent.width; height: 22
                    value: Player.frac
                    moving: Player.playing && cc.open
                    seekable: true
                    color: cc.primary
                    track: pal.track
                    onMoved: function(v) { Player.seekTo(v) }
                }
                Text { text: Player.clock(Player.pos) + "  /  " + Player.clock(Player.length); color: cc.dim; font.family: Fonts.numbers; font.pixelSize: 11; visible: Player.length > 0 }
                Row {
                    id: transport
                    spacing: 4
                    topPadding: 2
                    readonly property real unit: Math.max(0, Math.min(34, (parent.width - 4 * spacing) / 5.59))
                    Repeater {
                        model: [{ i: "skip_previous", g: "\uf048", a: "prev" }, { i: "fast_rewind", g: "\uf04a", a: "back" },
                                { i: "play", g: "", a: "toggle" },
                                { i: "fast_forward", g: "\uf04e", a: "fwd" }, { i: "skip_next", g: "\uf051", a: "next" }]
                        delegate: Rectangle {
                            readonly property bool big: modelData.a === "toggle"
                            width: transport.unit * (big ? 1.59 : 1); height: 38; radius: Look.sq ? 0 : (pm.pressed ? 12 : 19)
                            color: big ? cc.primary : (pm.containsMouse ? cc.cardHi : Qt.rgba(1, 1, 1, 0.06))
                            Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                            MIcon { anchors.centerIn: parent; size: parent.big ? 21 : 16; filled: true
                                name: parent.big ? (Player.playing ? "pause" : "play_arrow") : modelData.i
                                glyph: parent.big ? (Player.playing ? "\uf04c" : "\uf04b") : modelData.g
                                color: parent.big ? cc.inkPrimary : cc.fg }
                            MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.a === "toggle") Player.toggle()
                                    else if (modelData.a === "next") Player.next()
                                    else if (modelData.a === "prev") Player.prev()
                                    else Player.seekBy(modelData.a === "back" ? -10 : 10)
                                } }
                        }
                    }
                }
            }
        }
    }

    // ---------- the panel ----------
    Shadow { x: panel.x; y: panel.y; width: panel.width; height: panel.height; radius: Look.sq ? 0 : (panel.radius); opacity: panel.opacity; scale: panel.scale; transformOrigin: Item.TopRight
        on: Look.shadows && Look.shadowPanels }
    Rectangle {
        id: panel
        Frame { }      // V4.98 Minimal mode
        width: Math.max(0, Math.min(440, parent.width - 24))
        readonly property bool slides: Look.panelMotion?.style === "glide"
        x: parent.width - width - 12 + (slides ? 64 * (1 - cc.t) : 0)
        scale: slides ? 1 : 0.94 + 0.06 * cc.t
        transformOrigin: Item.TopRight
        anchors.top: parent.top; anchors.topMargin: 58
        readonly property real availableHeight: Math.max(0, parent.height - y - 12)
        height: {
            if (controls.editing) return Math.min(availableHeight, Math.max(320, fl.y + controls.implicitHeight + editFooter.height + 37))
            if (cc.tab === "audio") return Math.min(availableHeight, Math.max(224, fl.y + audioPage.contentHeight + 20))
            return availableHeight
        }
        Behavior on height {
            enabled: cc.motionEnabled && cc.t >= 1
            NumberAnimation { duration: Look.motionDuration(Look.lite ? 140 : 260); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.decel }
        }
        radius: Look.sq ? 0 : 32
        color: cc.surface
        border.width: 1
        border.color: pal.line
        opacity: cc.opacityProgress
        clip: true
        MouseArea { anchors.fill: parent }

        Item {
            id: head
            x: 16; y: 14; width: parent.width - 32; height: 44
            Controls.AbstractButton {
                id: closeButton
                width: 40; height: 40; anchors.verticalCenter: parent.verticalCenter
                hoverEnabled: true
                text: Tr.t(controls.editing ? "Cancel" : "Close")
                Accessible.name: text
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: text
                Controls.ToolTip.delay: 450
                background: Rectangle {
                    radius: Look.sq ? 0 : 20
                    color: closeButton.hovered || closeButton.visualFocus ? cc.cardHi : "transparent"
                }
                contentItem: MIcon { size: 20; name: "close"; glyph: ""; color: cc.fg }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                onClicked: {
                    if (controls.editing) controls.cancel()
                    else cc.open = false
                }
            }
            Item {
                id: tabs
                visible: !controls.editing
                property var widths: ({})
                function setWidth(key, width) {
                    widths = Object.assign({}, widths, { [key]: width })
                }
                anchors.centerIn: parent
                width: tabRow.width; height: 40
                // the selected pill slides and stretches to the tab you pick
                Rectangle {
                    x: cc.tab === "control" ? 0 : (tabs.widths.control || 0) + 4 + (cc.tab === "audio" ? 0 : (tabs.widths.audio || 0) + 4)
                    width: tabs.widths[cc.tab] || 0
                    height: 40; radius: Look.sq ? 0 : (20); color: cc.primary
                    Behavior on x { enabled: cc.motionEnabled; NumberAnimation { duration: Look.motionDuration(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
                    Behavior on width { enabled: cc.motionEnabled; NumberAnimation { duration: Look.motionDuration(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
                }
                Row {
                    id: tabRow
                    spacing: 4
                    Repeater {
                        model: [{ k: "control", n: Tr.t("Control"), i: "tune", g: "\uf1de" }, { k: "audio", n: Tr.t("Audio"), i: "graphic_eq", g: "󰑐" },
                                { k: "overview", n: Tr.t("Overview"), i: "dashboard", g: "\uf009" }]
                        delegate: Item {
                            readonly property bool on: cc.tab === modelData.k
                            width: tr.implicitWidth + (head.width >= 360 ? 30 : 20); height: 40
                            onWidthChanged: tabs.setWidth(modelData.k, width)
                            Component.onCompleted: tabs.setWidth(modelData.k, width)
                            Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (20); color: Qt.rgba(1, 1, 1, tbm.containsMouse && !parent.on ? 0.06 : 0) }
                            Row { id: tr; anchors.centerIn: parent; spacing: 6
                                MIcon { visible: head.width >= 360; size: 17; name: modelData.i; glyph: modelData.g; filled: parent.parent.on; color: parent.parent.on ? cc.inkPrimary : cc.fg; anchors.verticalCenter: parent.verticalCenter
                                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(300) } } }
                                Text { text: modelData.n; color: parent.parent.on ? cc.inkPrimary : cc.fg; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium; anchors.verticalCenter: parent.verticalCenter
                                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(300) } } } }
                            MouseArea { id: tbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("page-next"); cc.tab = modelData.k } }
                        }
                    }
                }
            }
            Text {
                visible: controls.editing
                anchors.centerIn: parent
                width: Math.max(0, parent.width - 2 * (finishControl.width + 10))
                elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                text: Tr.t("Control")
                color: cc.fg; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold
            }
            Loader {
                id: finishControl
                active: controls.editing
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: item ? Math.min(item.implicitWidth, head.width / 3) : 0
                height: 36
                sourceComponent: controls.finishButton
            }
            Rectangle {
                visible: !controls.editing
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 40; height: 40; radius: Look.sq ? 0 : 20
                color: gm.containsMouse ? cc.cardHi : cc.card
                Accessible.role: Accessible.Button
                Accessible.name: Tr.t("Settings")
                MIcon {
                    anchors.centerIn: parent; size: 18
                    name: "settings"; glyph: ""; color: cc.fg
                }
                MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { cc.open = false; ConfigBackend.openSettings("launcher") } }
            }
        }

        Flickable {
            id: fl
            x: 16; y: head.y + head.height + 12
            width: parent.width - 32
            height: parent.height - y - (editFooter.active ? editFooter.height + 21 : 16)
            visible: cc.tab !== "audio"
            contentHeight: cc.tabT < 0.5 ? ctl.implicitHeight : overviewLoader.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            // ================= Control =================
            Column {
                id: ctl
                visible: cc.tabT < 0.999
                opacity: Math.max(0, 1 - cc.tabT * 2.4)
                transform: Translate { x: -cc.tabT * 56 }
                width: fl.width
                spacing: 10

                ControlCenterGrid {
                    id: controls
                    width: parent.width
                    colors: pal
                    states: cc.controlStates
                    scrollHost: fl
                    motionEnabled: cc.motionEnabled
                    mediaComponent: largePlayer
                    active: cc.visible && cc.tab === "control"
                    onControlActivated: key => cc.activateControl(key)
                    onControlDetails: key => cc.openDetails(key)
                    onControlAdjusted: (key, value) => cc.adjustControl(key, value)
                }

                // ---- notifications
                Item {
                    id: notificationHeader
                    visible: !controls.editing
                    width: parent.width; height: 40
                    Row {
                        anchors.verticalCenter: parent.verticalCenter; spacing: 8
                        MIcon { size: 17; name: "notifications"; glyph: ""; color: cc.fg; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: Tr.t("Notifications"); color: cc.fg; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                        Text { visible: cc.nf && cc.nf.shellMode; text: cc.nf ? cc.nf.count + (cc.nf.count === 1 ? Tr.t(" notification") : Tr.t(" notifications")) : ""; color: cc.dim; font.family: Fonts.main; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Rectangle {
                        visible: !controls.editing && cc.nf && cc.nf.shellMode && cc.nf.count > 0
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: ca.implicitWidth + 26; height: 32; radius: Look.sq ? 0 : (16); color: cam.containsMouse ? cc.cardHi : cc.card
                        Row { id: ca; anchors.centerIn: parent; spacing: 5
                            MIcon { size: 15; name: "clear_all"; glyph: ""; color: cc.fg; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: Tr.t("Clear all"); color: cc.fg; font.family: Fonts.main; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter } }
                        MouseArea { id: cam; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("remove"); cc.nf.clearAll() } }
                    }
                }
                // V5.03: one group per app, newest first. A group of more than one shows its newest card on a stack
                // (the others peek out under it) and a header: how many, Show all, and an X that clears the group.
                Repeater {
                    model: controls.editing ? [] : cc.groups
                    delegate: Column {
                        id: grp
                        required property var modelData
                        required property int index
                        readonly property bool many: modelData.items.length > 1
                        readonly property bool opened: cc.openGroups[modelData.app] === true
                        width: ctl.width
                        spacing: 6
                        Item {
                            visible: grp.many
                            width: parent.width; height: 32
                            Row {
                                x: 6; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                Text { anchors.verticalCenter: parent.verticalCenter; text: grp.modelData.app; color: cc.fg
                                    font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.DemiBold
                                    width: Math.min(implicitWidth, grp.width - 190); elide: Text.ElideRight }
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; height: 20; width: Math.max(20, gn.implicitWidth + 12); radius: Look.sq ? 0 : 10
                                    color: cc.container
                                    Text { id: gn; anchors.centerIn: parent; text: grp.modelData.items.length; color: cc.inkContainer
                                        font.family: Fonts.main; font.pixelSize: 11; font.weight: Font.Bold } }
                            }
                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                                Rectangle {
                                    height: 30; width: gsr.implicitWidth + 22; radius: Look.sq ? 0 : 15
                                    color: gsm.containsMouse ? cc.cardHi : cc.card
                                    Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(120) } }
                                    Row { id: gsr; anchors.centerIn: parent; spacing: 4
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: grp.opened ? Tr.t("Show less") : Tr.t("Show all")
                                            color: cc.fg; font.family: Fonts.main; font.pixelSize: 12 }
                                        MIcon { anchors.verticalCenter: parent.verticalCenter; size: 16; name: "expand_more"; glyph: ""; color: cc.fg
                                            rotation: grp.opened ? 180 : 0; Behavior on rotation { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(260); easing.type: Easing.OutBack } } } }
                                    MouseArea { id: gsm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { const o = Object.assign({}, cc.openGroups); o[grp.modelData.app] = !grp.opened; cc.openGroups = o } }
                                }
                                Rectangle {
                                    width: 30; height: 30; radius: Look.sq ? 0 : 15
                                    color: gxm.containsMouse ? cc.cardHi : cc.card
                                    MIcon { anchors.centerIn: parent; size: 16; name: "close"; glyph: ""; color: cc.fg }
                                    MouseArea { id: gxm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { Sfx.play("remove"); const l = grp.modelData.items.slice(); for (const n of l) cc.nf.dismiss(n) } }
                                }
                            }
                        }
                        Repeater {
                            model: grp.many && !grp.opened ? [grp.modelData.items[0]] : grp.modelData.items
                            delegate: NotifCard { width: grp.width; n: modelData; nf: cc.nf; onClosed: cc.nf.dismiss(modelData) }
                        }
                        // the stack: the cards under the newest one peek out at its bottom
                        Item {
                            visible: grp.many && !grp.opened
                            width: parent.width; height: grp.modelData.items.length > 2 ? 12 : 4
                            z: -1
                            Rectangle { visible: grp.modelData.items.length > 2; x: 28; y: -6; width: parent.width - 56; height: 18; radius: Look.sq ? 0 : 12
                                color: Qt.rgba(cc.cardHi.r, cc.cardHi.g, cc.cardHi.b, 0.35) }
                            Rectangle { x: 14; y: -14; width: parent.width - 28; height: 18; radius: Look.sq ? 0 : 12
                                color: Qt.rgba(cc.cardHi.r, cc.cardHi.g, cc.cardHi.b, 0.6) }
                        }
                    }
                }
                // nothing new
                Column {
                    visible: !controls.editing && cc.nf && cc.nf.shellMode && cc.nf.count === 0
                    width: parent.width
                    topPadding: 18; bottomPadding: 18
                    spacing: 8
                    Blob { anchors.horizontalCenter: parent.horizontalCenter; width: 64; height: 64; kind: Look.shape; color: cc.card
                        MIcon { anchors.centerIn: parent; size: 24; name: "notifications_paused"; glyph: ""; color: cc.dim } }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: Tr.t("All caught up"); color: cc.dim; font.family: Fonts.main; font.pixelSize: 13 }
                }
                // Windows shows them
                Rectangle {
                    visible: !controls.editing && !(cc.nf && cc.nf.shellMode)
                    width: parent.width; height: 120; radius: Look.sq ? 0 : (22); color: cc.card
                    Column {
                        x: 16; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 32; spacing: 8
                        Text { width: parent.width; wrapMode: Text.WordWrap; text: Tr.t("Windows shows your notifications now. Let the shell show them here, with its own pop-ups?"); color: cc.dim; font.family: Fonts.main; font.pixelSize: 12 }
                        Row { spacing: 8
                            Rectangle { width: u1.implicitWidth + 28; height: 36; radius: Look.sq ? 0 : (18); color: cc.primary
                                Text { id: u1; anchors.centerIn: parent; text: Tr.t("Use the shell"); color: cc.inkPrimary; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ConfigBackend.useShellNotifications() } }
                            Rectangle { width: u2.implicitWidth + 28; height: 36; radius: Look.sq ? 0 : (18); color: cc.cardHi
                                Text { id: u2; anchors.centerIn: parent; text: Tr.t("Notifications"); color: cc.fg; font.family: Fonts.main; font.pixelSize: 13 }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { cc.open = false; Qt.openUrlExternally("ms-settings:notifications") } } } }
                    }
                }
            }

            // ================= Overview =================
            Loader {
                id: overviewLoader
                active: cc.tabT > 0.001
                width: fl.width
                sourceComponent: Column {
                    id: ov
                    visible: cc.tabT > 0.001
                    opacity: Math.max(0, (cc.tabT - 0.3) / 0.7)
                    transform: Translate { x: (1 - cc.tabT) * 56 }
                    width: fl.width
                    spacing: 12
                    // the time
                    Rectangle {
                        width: parent.width; height: 140; radius: Look.sq ? 0 : (28); color: cc.container
                        clip: true
                        Blob { width: 150; height: 150; x: parent.width - 120; y: -30; kind: Look.shape; color: Qt.rgba(1, 1, 1, 0.06)
                            SlowSpin { turn: 360; period: 40000; running: cc.open && cc.tab === "overview" } }
                        Column {
                            x: 22; anchors.verticalCenter: parent.verticalCenter
                            Text { text: cc.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat); color: cc.inkContainer; font.family: Fonts.numbers; font.pixelSize: 48; font.weight: Font.Medium }
                            Text { text: cc.now.toLocaleDateString(Tr.loc, "dddd, d MMMM"); color: cc.inkContainer; opacity: 0.85; font.family: Fonts.main; font.pixelSize: 14 }
                        }
                    }
                    // a calendar of this month
                    Rectangle {
                        width: parent.width; height: cal.implicitHeight + 28; radius: Look.sq ? 0 : (26); color: cc.card
                        Column {
                            id: cal
                            x: 14; y: 14; width: parent.width - 28; spacing: 6
                            readonly property var first: new Date(cc.now.getFullYear(), cc.now.getMonth(), 1)
                            readonly property int lead: (first.getDay() + 6) % 7
                            readonly property int days: new Date(cc.now.getFullYear(), cc.now.getMonth() + 1, 0).getDate()
                            Text { text: cc.now.toLocaleDateString(Tr.loc, "MMMM yyyy"); color: cc.fg; font.family: Fonts.title; font.pixelSize: 15; font.weight: Font.DemiBold }
                            Grid {
                                columns: 7
                                width: parent.width
                                readonly property real cw: width / 7
                                Repeater {
                                    model: Tr.week(true)
                                    delegate: Text { width: parent.cw; horizontalAlignment: Text.AlignHCenter; text: modelData; color: cc.dim; font.family: Fonts.main; font.pixelSize: 11 }
                                }
                                Repeater {
                                    model: cal.lead + cal.days
                                    delegate: Item {
                                        width: parent.cw; height: 34
                                        readonly property int d: index - cal.lead + 1
                                        readonly property bool today: d === cc.now.getDate()
                                        Blob { visible: parent.today; anchors.centerIn: parent; width: 32; height: 32; kind: Look.shape; color: cc.primary }
                                        Text { anchors.centerIn: parent; visible: parent.d > 0; text: parent.d; color: parent.today ? cc.inkPrimary : cc.fg
                                            font.family: Fonts.numbers; font.pixelSize: 13; font.weight: parent.today ? Font.Bold : Font.Normal }
                                    }
                                }
                            }
                        }
                    }
                    // how busy the computer is
                    Row {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: [{ k: "cpu", n: "CPU" }, { k: "ram", n: "RAM" }, { k: "gpu", n: "GPU" }]
                            delegate: Rectangle {
                                width: (ov.width - 16) / 3; height: 120; radius: Look.sq ? 0 : (24); color: cc.card
                                Item {
                                    anchors.horizontalCenter: parent.horizontalCenter; y: 12
                                    width: 72; height: 72
                                    Blob { anchors.fill: parent; kind: Look.shape; color: cc.container }
                                    Text { anchors.centerIn: parent; text: cc.st[modelData.k] == null ? "—" : cc.st[modelData.k] + "%"; color: cc.inkContainer; font.family: Fonts.numbers; font.pixelSize: 18; font.weight: Font.DemiBold }
                                }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; text: modelData.n; color: cc.dim; font.family: Fonts.main; font.pixelSize: 12 }
                            }
                        }
                    }
                }
            }
        }
        Loader {
            id: editFooter
            active: cc.tab === "control"
            x: 16; y: parent.height - height - 13
            width: parent.width - 32; height: controls.editing && controls.status !== "" ? 54 : 34
            sourceComponent: controls.footer
        }
        Loader {
            id: audioPage
            readonly property real contentHeight: item ? item.contentHeight : 0
            anchors.fill: fl
            active: cc.tab === "audio" && cc.visible
            sourceComponent: Flickable {
                id: audioView
                contentHeight: audioContent.y + audioContent.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Controls.ScrollBar.vertical: Basic.ScrollBar { }
                Column {
                    id: audioContent
                    readonly property var colors: pal
                    x: 4; y: 4
                    width: audioView.width - 12
                    spacing: 8
                    AudioPlayer { width: parent.width; pal: audioContent.colors }
                    AudioMixer { width: parent.width; pal: audioContent.colors }
                }
            }
        }

    }

    Loader {
        id: galleryLoader
        z: 8
        active: cc.open && controls.galleryOpen && cc.tab === "control"
        sourceComponent: ControlCenterGallery {
            id: gallery
            visible: cc.open && controls.galleryOpen && cc.tab === "control"
            readonly property real inset: panel.border.width + 3
            readonly property bool beside: panel.x >= 315
            width: beside ? Math.min(380, panel.x - 24) : Math.max(0, Math.min(380, panel.width - 2 * inset))
            x: beside ? panel.x - width - 12 : panel.x + (panel.width - width) / 2
            y: beside ? panel.y : panel.y + fl.y + (fl.height - height) / 2
            maximumHeight: Math.max(0, Math.min(beside ? panel.availableHeight : fl.height, 620))
            z: 8
            colors: pal
            available: controls.availableControls
            states: cc.controlStates
            dragSurface: cc.contentItem
            canDrag: beside
            onDismissed: controls.toggleGallery()
            onAddRequested: (key, size) => {
                controls.add(key, size)
                if (!beside) controls.toggleGallery()
            }
            onDragStarted: (key, size) => controls.startGalleryDrag(key, size, cc.contentItem)
            onDragPosition: position => controls.moveGalleryDrag(position)
            onDragFinished: drop => controls.finishGalleryDrag(drop)
        }
    }
}
