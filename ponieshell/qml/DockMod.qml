import PonieShell.Backend 1.0
import QtQuick

// One module of the dock (V4.92; Edit mode > Dock > Modules), like the icons on a phone's status bar:
//   clock, battery, volume, network, bluetooth, weather, sysmon (CPU and memory), search (opens the launcher),
//   notifications (the control center; right click: do not disturb), power (the session menu), control (the control
//   center). The song that plays ("music") is the dock's own media pill (Dock.qml).
// Each sits on a small tonal pill as tall as the dock's apps; on a dock at the side it stands upright and narrow.
Item {
    id: dm
    property string kind: ""
    property var host: null              // the dock (not "dock": "dock: dock" would point at itself)
    property var np: null                // NPal
    readonly property bool vert: host ? host.vert : false
    readonly property real tile: host ? host.tile : 40
    readonly property real pillSize: host && host.grouped ? host.groupThickness : tile
    // a module with nothing to show (no battery) takes no room
    readonly property bool shown: kind !== "battery" || hasBatt
    visible: shown
    width: !shown ? 0 : (vert ? pillSize : Math.max(pillSize, body.implicitWidth + 24))
    height: !shown ? 0 : (vert ? Math.max(pillSize, body.implicitHeight + 18) : pillSize)

    // PowerMenu and VolumeMenu expect screen-relative coordinates, not the
    // local x in the centered (or right-aligned) Dock window.
    function sx() { return Math.round(mapToGlobal(width / 2, 0).x - bar.screenX) }
    function at() { return host.edge === "bottom" ? Math.round(host.edgeInset + host.thick + 22) : -1 }
    readonly property var bar: host.host
    readonly property bool hasBatt: bar.hasBatt
    readonly property int battPct: bar.battPct
    readonly property bool charging: bar.charging
    readonly property real vol: Vol.level
    readonly property bool muted: Vol.muted
    readonly property var svc: PowerBackend.controls
    Component.onCompleted: if (kind === "network" || kind === "bluetooth") PowerBackend.refreshControls()
    property var now: new Date()
    Timer { interval: 15000; running: dm.kind === "clock" && dm.visible; repeat: true; triggeredOnStart: true; onTriggered: dm.now = new Date() }
    function two(n) { return n < 10 ? "0" + n : "" + n }
    // the weather: asked when the module comes, then every half hour
    Timer { interval: 1800000; running: dm.kind === "weather"; repeat: true; triggeredOnStart: true; onTriggered: StatsBackend.refreshWx(true) }
    // CPU and memory from the shared Windows sampler, every 2 s
    readonly property real cpu: (bar.st.cpu || 0) / 100
    readonly property real ram: (bar.st.ram || 0) / 100

    Rectangle {
        anchors.fill: parent
        radius: Look.sq ? 0 : Math.min(Math.min(width, height) / 2, dm.host && dm.host.grouped ? Infinity : 22)
        color: dm.host ? dm.host.buttonFill(false, ma.containsMouse) : "transparent"
        Behavior on color { ColorAnimation { duration: 140 } }
        scale: ma.pressed ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: 160; easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
    }

    Loader {
        id: body
        anchors.centerIn: parent
        sourceComponent: ({ clock: cClock, battery: cBatt, volume: cVol, network: cIcon, bluetooth: cIcon, weather: cWx,
                            sysmon: cSys, search: cSearch, notifications: cIcon, power: cIcon, control: cIcon })[dm.kind] || null
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(m) {
            const right = m.button === Qt.RightButton
            try { Sfx.play("click") } catch (e) { }
            switch (dm.kind) {
            case "clock": case "control": dm.bar.panel("notifications"); break
            case "volume":
                if (right) Vol.toggleMute()
                else dm.bar.showVolume(dm.sx(), -1, dm.at())
                break
            case "network": if (!right) dm.bar.showWireless("wifi", dm.sx(), -1, dm.at()); else Qt.openUrlExternally("ms-settings:network-wifi"); break
            case "bluetooth": if (!right) dm.bar.showWireless("bluetooth", dm.sx(), -1, dm.at()); else Qt.openUrlExternally("ms-settings:bluetooth"); break
            case "weather": StatsBackend.refreshWx(true); break
            case "sysmon": ConfigBackend.openTaskManager(); break
            case "search": dm.bar.panel("launcher"); break
            case "notifications":
                if (right) ConfigBackend.setDnd(!dm.bar.notifications.dnd)
                else dm.bar.panel("notifications")
                break
            case "power": dm.bar.panel("power", dm.sx(), -1, dm.at()); break
            }
        }
        onWheel: function(w) { if (dm.kind === "volume") Vol.nudge(null, w.angleDelta.y > 0 ? 0.05 : -0.05) }
    }

    // ---------- the faces ----------
    Component { id: cClock
        Column {
            spacing: 0
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: dm.vert ? dm.two(dm.now.getHours()) + "\n" + dm.two(dm.now.getMinutes()) : dm.two(dm.now.getHours()) + ":" + dm.two(dm.now.getMinutes())
                horizontalAlignment: Text.AlignHCenter; lineHeight: 0.9
                color: dm.np.fg; font.family: Fonts.main; font.pixelSize: dm.vert ? 15 : Math.round(dm.tile * 0.4); font.weight: Font.DemiBold }
            Text { visible: !dm.vert && dm.tile >= 34; anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(dm.now, "ddd d MMM"); color: dm.np.dim; font.family: Fonts.main; font.pixelSize: 10 }
        }
    }
    Component { id: cBatt
        Grid {
            columns: dm.vert ? 1 : 2; spacing: 4
            horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
            MIcon { size: 18; name: dm.charging ? "battery_charging_full" : "battery_full"; glyph: String.fromCodePoint(dm.charging ? 0xF0084 : 0xF0079)
                color: !dm.charging && dm.battPct <= 15 ? (Look.macMode && Look.macLight ? "#ff3b30" : "#ff8a80") : dm.np.primary }
            Text { text: dm.battPct + (dm.vert ? "" : "%"); color: dm.np.fg; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
        }
    }
    Component { id: cVol
        Grid {
            columns: dm.vert ? 1 : 2; spacing: 4
            horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
            MIcon { size: 18; color: dm.muted ? dm.np.dim : dm.np.primary
                name: dm.muted ? "volume_off" : (dm.vol < 0.34 ? "volume_mute" : (dm.vol < 0.67 ? "volume_down" : "volume_up"))
                glyph: String.fromCodePoint(dm.muted ? 0xF0581 : (dm.vol < 0.34 ? 0xF057F : (dm.vol < 0.67 ? 0xF0580 : 0xF057E))) }
            Text { text: Math.round(dm.vol * 100) + (dm.vert ? "" : "%"); color: dm.muted ? dm.np.dim : dm.np.fg; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
        }
    }
    Component { id: cIcon
        MIcon {
            size: 19
            readonly property bool on: dm.kind === "network" ? dm.svc.wifi === true : (dm.kind === "bluetooth" ? dm.svc.bluetooth === true
                                       : (dm.kind === "notifications" ? dm.bar.notifications.dnd !== true : true))
            color: on ? (dm.kind === "power" ? dm.np.fg : dm.np.primary) : dm.np.dim
            name: ({ network: on ? "wifi" : "wifi_off", bluetooth: on ? "bluetooth" : "bluetooth_disabled",
                     notifications: on ? "notifications" : "notifications_off", power: "power_settings_new", control: "tune" })[dm.kind] || ""
            glyph: String.fromCodePoint(({ network: on ? 0xF05A9 : 0xF05AA, bluetooth: on ? 0xF00AF : 0xF00B2,
                     notifications: on ? 0xF009A : 0xF009B, power: 0xF0425, control: 0xF062E })[dm.kind] || 0x20)
        }
    }
    Component { id: cWx
        Grid {
            columns: dm.vert ? 1 : 2; spacing: 5
            horizontalItemAlignment: Grid.AlignHCenter; verticalItemAlignment: Grid.AlignVCenter
            WxIcon { size: 18; cond: dm.bar.wx ? dm.bar.wx.cond : ""; color: dm.np.primary
                night: { const h = dm.now.getHours(); return h < 6 || h >= 19 } }
            Text { text: dm.bar.wx ? dm.bar.wx.temp + "°" : "--"; color: dm.np.fg; font.family: Fonts.main; font.pixelSize: 13; font.weight: Font.Medium }
        }
    }
    Component { id: cSys
        Grid {
            columns: dm.vert ? 1 : 2; spacing: 6
            Repeater {
                model: [["CPU", dm.cpu], ["RAM", dm.ram]]
                delegate: Item {
                    required property var modelData
                    width: 28; height: 28
                    Canvas {
                        id: ring
                        anchors.fill: parent
                        readonly property color ringColor: dm.np.primary
                        readonly property color ringTrack: dm.np.track
                        onRingColorChanged: requestPaint()
                        onRingTrackChanged: requestPaint()
                        property real v: modelData[1]
                        onVChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d"); c.reset()
                            c.lineWidth = 3; c.lineCap = "round"
                            c.strokeStyle = ring.ringTrack; c.beginPath(); c.arc(14, 14, 11, 0, Math.PI * 2); c.stroke()
                            c.strokeStyle = ring.ringColor; c.beginPath(); c.arc(14, 14, 11, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.02, v)); c.stroke()
                        }
                    }
                    Text { anchors.centerIn: parent; text: Math.round(modelData[1] * 100); color: dm.np.fg; font.family: Fonts.main; font.pixelSize: 9; font.weight: Font.DemiBold }
                }
            }
        }
    }
    Component { id: cSearch
        Row {
            spacing: 8
            MIcon { anchors.verticalCenter: parent.verticalCenter; size: 18; name: "search"; glyph: ""; color: dm.np.primary }
            Text { visible: !dm.vert; anchors.verticalCenter: parent.verticalCenter; text: Tr.t("Search apps ..."); width: 110; elide: Text.ElideRight
                color: dm.np.dim; font.family: Fonts.main; font.pixelSize: 13 }
        }
    }
    // a module can be wider than its own room on a narrow dock: the clock's date never overflows the pill
    clip: false
}
