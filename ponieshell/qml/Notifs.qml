import QtQuick
import QtQuick.Window
import PonieShell.Backend 1.0

// Notifs.qml and the notification section of ControlCenter.qml @ f311fd2.
Item {
    id: nfy
    required property var host
    property bool history: false
    readonly property bool shellMode: ConfigBackend.ccConfig.engine === "shell"
    readonly property bool dnd: ConfigBackend.ccConfig.dnd === true ||
        (ConfigBackend.gaming === true && ConfigBackend.effectsConfig.dnd === true)
    readonly property var list: NotificationBackend.items
    readonly property int count: list.length
    readonly property bool watch: shellMode && !dnd
    Connections {
        target: ConfigBackend
        ignoreUnknownSignals: true
        function onRecordNotice(title, body) {
            if (nfy.watch) nfy.arrive({ appName: "PonieShell", summary: Tr.t(title),
                                       body: body, created: Date.now(), urgency: 1 })
        }
        function onTestNotificationRequested(title, body) {
            // A local preview has no Windows notification ID or history entry.
            if (nfy.watch) nfy.arrive({ appName: "PonieShell", summary: title,
                                       body: body, created: Date.now(), urgency: 1 })
        }
        function onUpdateAvailable(version) {
            if (nfy.dnd) return
            const p = nfy.pops.slice()
            p.unshift({ key: ++nfy.seq, n: { id: "shell-update", appName: "PonieShell",
                summary: "PonieShell v" + version, body: "Update Center", created: Date.now(), urgency: 1 } })
            nfy.pops = p
            if (p.length > 4) nfy.leave(p[p.length-1].key)
            ConfigBackend.markNotified()
        }
    }
    Component.onCompleted: NotificationBackend.watch(watch)
    onWatchChanged: {
        NotificationBackend.watch(watch)
        if (watch) NotificationBackend.refresh()
    }
    Connections {
        target: NotificationBackend
        function onArrived(n) { if (nfy.watch) nfy.arrive(n) }
    }
    property var pops: []              // notifications on screen right now
    property var leaving: []           // pop-ups that are on their way out

    // ---------- Settings > Notifications ----------
    readonly property var ns: ConfigBackend.notifyConfig
    function v(k, d) { return ns[k] !== undefined ? ns[k] : d }
    readonly property string theme: v("colors", "shell")
    readonly property real popupAlpha: v("popup_opacity", 0.94)
    readonly property real ccAlpha: v("opacity", 0.90)
    readonly property bool popupBlur: v("blur_popups", true) !== false
    readonly property bool ccBlur: v("blur", true) !== false
    readonly property string posX: v("pos_x", "right")
    readonly property string posY: v("pos_y", "top")
    readonly property int popW: v("popup_width", 380)
    readonly property int timeout: v("timeout", 6)
    readonly property bool sticky: v("critical_sticky", true)
    readonly property int radius: v("radius", 22) + 4
    readonly property int fontSize: v("font_size", 14)
    readonly property bool images: v("images", true)
    NPal { id: popPal; theme: nfy.theme; alpha: nfy.popupAlpha }
    readonly property var pal: popPal
    function urgent(n) { return n.urgency === 2 }
    // every pop-up is {key, n}: pop-ups are found by their number, so closing one never depends on the
    // notification object (it is gone as soon as it is dismissed)
    property int seq: 0
    property var drops: []             // keys to dismiss for good once they are gone
    signal islandNotification(var n)
    property string islandEdge: ""    // empty when the centered island is unavailable
    readonly property bool islandTakes: posX === "center" && posY === islandEdge
    function arrive(n) {
        if (dnd && !urgent(n)) return
        ConfigBackend.notificationSound(n.appName || "", n.replaced === true)
        if (islandTakes && !urgent(n)) {
            islandNotification(n)
        } else {
            const p = pops.slice()
            p.unshift({key: ++seq, n: n})
            pops = p
            if (p.length > 4) leave(p[p.length - 1].key)
        }
    }
    function find(key) { for (let i = 0; i < pops.length; i++) if (pops[i].key === key) return pops[i]; return null }
    // a pop-up first plays its way out, then leaves the list (and only then is the notification let go)
    function leave(key, andDismiss) {
        const e = find(key)
        if (!e) return
        if (andDismiss && e.n.id !== undefined && drops.indexOf(key) < 0) drops = drops.concat([key])
        if (leaving.indexOf(key) >= 0) return
        leaving = leaving.concat([key])
        goneT.restart()
    }
    Timer {
        id: goneT; interval: Look.motionDuration(280)
        onTriggered: {
            const l = nfy.leaving
            const gone = nfy.pops.filter(function(x) { return l.indexOf(x.key) >= 0 })
            nfy.pops = nfy.pops.filter(function(x) { return l.indexOf(x.key) < 0 })
            nfy.leaving = []
            const d = nfy.drops
            nfy.drops = d.filter(function(k) { return l.indexOf(k) < 0 })
            gone.forEach(function(x) { if (d.indexOf(x.key) >= 0) { try { NotificationBackend.dismiss(x.n.id) } catch (e) { } } })
        }
    }
    function unpop(key) { leave(key, false) }
    function dismissPop(key) { leave(key, true) }
    // from the control center's list
    function dismiss(n) {
        if (n.id === undefined) return
        for (let i = 0; i < pops.length; i++) if (pops[i].n.id === n.id) { leave(pops[i].key, true); return }
        NotificationBackend.dismiss(n.id)
    }
    function clearAll() {
        const l = list.slice()
        for (const n of l) dismiss(n)
    }

    Loader {
        active: nfy.pops.length > 0 && (nfy.shellMode || nfy.pops.some(p => p.n.id === "shell-update"))
        sourceComponent: Window {
            id: popWin
            visible: true
            flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
            color: "transparent"
            width: nfy.popW + 2 * 20
            height: Math.max(10, popCol.implicitHeight + 40)
            x: nfy.host.screenX + (nfy.posX === "left" ? 4 : nfy.posX === "right" ? nfy.host.screenW - width - 4 : (nfy.host.screenW - width) / 2)
            y: nfy.host.screenY + (nfy.posY === "top" ? 50 : nfy.host.screenH - height - 10)
            Column {
                id: popCol
                x: 20; y: nfy.posY === "top" ? 16 : parent.height - height - 16
                width: nfy.popW
                spacing: 10
                // the others slide softly to make room
                move: Transition { enabled: Look.motionEnabled; NumberAnimation { properties: "y"; duration: Look.motionDuration(460); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
                Repeater {
                    model: nfy.pops
                    delegate: NotifCard {
                        required property var modelData
                        readonly property int key: modelData.key
                        width: popCol.width
                        n: modelData.n
                        nf: nfy
                        popup: true
                        out: nfy.leaving.indexOf(key) >= 0
                        onClosed: n.id === "shell-update" ? nfy.unpop(key) : nfy.dismissPop(key)
                        MouseArea {
                            anchors.fill: parent
                            anchors.rightMargin: 48
                            enabled: parent.n.id === "shell-update"
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { nfy.unpop(parent.key); ConfigBackend.openSettings("update") }
                        }
                        onTimedOut: nfy.unpop(key)
                    }
                }
            }
        }
    }
    readonly property bool overviewActive: center.item?.overviewActive ?? false
    function showSection(notifications) {
        if (history && center.item?.tab === "control" && center.item.atNotifications === notifications) {
            history = false
            return
        }
        history = true
        if (center.item) center.item.showSection(notifications)
    }
    onHistoryChanged: {
        if (center.item) idle.restart()
        if (history) {
            if (!center.item) {
                center.setSource("ControlCenter.qml", {host: host, nf: nfy})
                center.active = true
                if (!center.item) { center.active = false; history = false }
                else idle.restart()
            } else center.item.open = true
        } else if (center.item) center.item.open = false
    }
    Loader {
        id: center
        active: false
        // LazyPanel.qml @ f311fd2. Closing by Escape or focus loss also
        // has to clear history so a second click can reopen immediately.
        Timer {
            id: idle
            interval: 120000; repeat: true
            onTriggered: if (!center.item?.open && !center.item?.visible) {
                stop()
                center.active = false
            }
        }
        Connections {
            target: center.item
            function onOpenChanged() { if (!center.item.open) nfy.history = false }
        }
    }
}
