import QtQuick

// One notification, in the look of the control center: the app's icon inside your shape, the app and the time,
// the title, the text and a close button. Windows exposes only the sender logo here.
// As a pop-up it grows in from its side (Material 3 emphasized-decelerate), shows how long it stays as a thin
// line that runs out, waits longer for what matters (the pointer on it keeps it) and slips away when it goes.
Item {
    id: nc
    property var n: null
    property var nf: null                // Notifs.qml: theme, sizes
    property bool popup: false
    property bool out: false             // on its way out
    signal closed()
    signal timedOut()
    NPal {
        id: fallback
        theme: Look.golden && nc.popup ? (nc.nf?.theme ?? "shell") : "shell"
        alpha: Look.golden && nc.popup ? (nc.nf?.popupAlpha ?? 0.9) * Look.glassOpacity : 0.9
    }
    property var historyPalette: null
    property bool inViewport: true
    readonly property var pal: historyPalette ?? (Look.golden && popup ? fallback : (nf?.pal ?? fallback))
    readonly property bool urgent: n && n.urgency === 2
    readonly property color warning: Look.macMode && Look.macLight ? "#ff3b30" : "#FFB4AB"
    readonly property var made: new Date(n?.created ?? Date.now())
    readonly property int fs: nf ? nf.fontSize : 14
    readonly property bool glass: Look.liquid
    readonly property bool narrow: glass && !popup && width < 300
    readonly property bool fromRight: !nf || nf.posX !== "left"
    implicitHeight: body.implicitHeight + 2 * body.y
    height: implicitHeight

    // in and out: t runs evenly, the card eases on its own
    property real t: 0
    function ease(p) { return 1 - Math.pow(1 - p, 4) }
    readonly property real et: Look.liquid ? Look.settle(t) : ease(t)
    Component.onCompleted: { t = 1; if (waits) lifeAnim.restart() }
    onOutChanged: if (out) t = 0
    Behavior on t { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(nc.out ? 240 : 640); easing.type: Easing.Linear } }
    opacity: nc.popup ? Math.min(1, et * 1.4) : 1
    scale: nc.popup ? (Look.glassSprings ? Look.popoverScale(et, width) : 0.92 + 0.08 * et) : 1
    transformOrigin: fromRight ? Item.Right : Item.Left
    transform: Translate { x: nc.popup ? (1 - nc.et) * (nc.fromRight ? 70 : -70) : 0 }

    // how long it stays
    readonly property int life: n && n.expireTimeout > 0 ? Math.max(3000, n.expireTimeout) : (nf ? nf.timeout * 1000 : 6000)
    readonly property bool waits: nc.popup && !nc.out && !hov.hovered && !(nc.urgent && (!nf || nf.sticky))
    property real remain: 1
    NumberAnimation { id: lifeAnim; target: nc; property: "remain"; to: 0; duration: nc.life }
    onWaitsChanged: { if (waits) { lifeAnim.duration = Math.max(400, nc.life * remain); lifeAnim.restart() } else lifeAnim.stop() }
    onRemainChanged: if (remain <= 0.001 && nc.waits) nc.timedOut()

    Shadow { anchors.fill: bg; radius: Look.sq ? 0 : (bg.radius); on: nc.popup && Look.shadows && Look.shadowNotif; size: Look.shadowSize * 0.75; strength: Look.shadowStrength * 0.9; opacity: Look.golden ? nc.pal.a : 1 }
    Rectangle {
        id: bg
        ShellGlass {
            id: cardGlass
            on: Look.liquid && (nc.popup || (!!nc.historyPalette && nc.inViewport))
            nativeBlur: nc.popup ? (nc.nf?.popupBlur ?? true) : (nc.nf?.ccBlur ?? true)
            dark: !nc.pal.light
            lensColor: nc.pal.lensColor ?? null
            materialRole: liveGlass ? "note" : nc.historyPalette ? "tile" : "regular"
            scene: nc.historyPalette?.glassSource ?? null
            // Golden history already receives the combined alpha from ControlCenter.
            opacity: !Look.golden && nc.historyPalette ? (nc.nf?.ccAlpha ?? nc.pal.a) : nc.pal.a
        }
        Frame { }      // V4.98 Minimal mode
        anchors.fill: parent
        radius: Look.sq ? 0 : (nc.nf ? nc.nf.radius : 26)
        color: nc.popup || nc.historyPalette ? nc.pal.surface : nc.glass ? nc.pal.inset : nc.pal.card
        border.width: nc.urgent ? 1.5 : (nc.historyPalette || (Look.golden && cardGlass.painted)) ? 0 : (nc.popup || nc.glass ? 1 : 0)
        border.color: nc.urgent ? nc.warning : nc.pal.line
        clip: true
        // the time it has left, as a thin line along the bottom
        Rectangle {
            visible: nc.popup && !(nc.urgent && (!nc.nf || nc.nf.sticky))
            anchors.bottom: parent.bottom; anchors.bottomMargin: 6
            x: 18; height: nc.glass ? 1 : 3; radius: Look.sq ? 0 : (2)
            width: Math.max(0, (parent.width - 2 * x) * nc.remain)
            color: Qt.rgba(nc.pal.primary.r, nc.pal.primary.g, nc.pal.primary.b, 0.55)
        }
    }
    HoverHandler { id: hov }

    // the icon, in your shape; a picture (a profile photo, an avatar) fills a circle instead
    readonly property string iconSrc: n?.appIcon ?? ""
    Item {
        id: ic
        x: nc.narrow ? 15 : 16; y: nc.narrow ? 13 : 16; width: nc.narrow ? 30 : nc.glass ? 40 : 46; height: width
        Blob { anchors.fill: parent; kind: Look.shape; visible: !icImg.visible && !nc.glass
            color: nc.urgent ? (Look.macMode ? nc.pal.track : Qt.rgba(1, 0.42, 0.42, 0.35)) : nc.pal.container
            SlowSpin { turn: 360; period: 30000; running: nc.popup && !nc.glass && !Look.lite } }
        Rectangle {
            anchors.fill: parent
            visible: nc.glass
            radius: width / 4
            color: nc.pal.track
            border.width: 0
        }
        Image {
            id: icImg
            anchors.centerIn: parent
            width: nc.narrow ? 22 : nc.glass ? 32 : 26; height: width
            sourceSize.width: 64; sourceSize.height: 64
            source: nc.iconSrc
            asynchronous: true; visible: status === Image.Ready && sourceSize.width > 1
        }
        MIcon { anchors.centerIn: parent; size: 20; filled: true; name: nc.urgent ? "warning" : "notifications"; glyph: ""
            color: nc.urgent ? nc.warning : nc.glass ? nc.pal.fg : nc.pal.inkContainer; visible: !icImg.visible }
    }
    Column {
        id: body
        x: nc.narrow ? 54 : nc.glass ? 68 : 76; y: nc.narrow ? 12 : 15
        width: parent.width - x - 44
        spacing: nc.narrow ? 2 : 3
        Row {
            width: parent.width
            spacing: 6
            Text { width: Math.min(implicitWidth, Math.max(0, parent.width - stamp.implicitWidth - parent.spacing))
                elide: Text.ElideRight; textFormat: Text.PlainText; text: nc.n ? (nc.n.appName || "Notification") : ""; color: nc.pal.dim; font.family: Fonts.main; font.pixelSize: Math.max(11, nc.fs - 2) }
            Text { id: stamp; text: "·  " + nc.made.toLocaleTimeString(Qt.locale(), Locale.ShortFormat); color: nc.pal.dim; font.family: Fonts.main; font.pixelSize: Math.max(11, nc.fs - 2) }
        }
        Text { width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            textFormat: Text.PlainText; text: nc.n ? (nc.n.summary || "") : ""; color: nc.pal.fg; font.family: Fonts.main; font.pixelSize: nc.narrow ? nc.fs : nc.fs + 1; font.weight: Font.DemiBold }
        Text { x: nc.narrow ? -38 : 0; width: parent.width - x + (nc.narrow ? 28 : 0); wrapMode: Text.Wrap; maximumLineCount: nc.popup ? 3 : 6; elide: Text.ElideRight; visible: text !== ""
            textFormat: Text.PlainText
            text: nc.n ? (nc.n.body || "") : ""; color: nc.pal.fg; font.family: Fonts.main; font.pixelSize: nc.fs
        }
    }
    Rectangle {
        anchors.right: parent.right; anchors.rightMargin: 12; y: nc.narrow ? 9 : 12
        width: 30; height: 30; radius: Look.sq ? 0 : (15)
        color: xm.containsMouse ? nc.pal.cardHi : "transparent"
        MIcon { anchors.centerIn: parent; size: 16; name: "close"; glyph: ""; color: nc.pal.dim }
        MouseArea { id: xm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { Sfx.play("remove"); nc.closed() } }
    }
}
