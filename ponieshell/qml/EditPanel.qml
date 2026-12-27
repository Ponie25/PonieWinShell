import QtQuick

// Widget section of EditPanel.qml @ f311fd2.
Item {
    id: ep
    property var ed: null                   // EditorWindow
    readonly property var root: ed ? ed.root : null
    property bool shown: false
    width: 300
    height: Math.min(parent ? parent.height - 40 : 800, col.implicitHeight + 28)

    property real t: 0
    NumberAnimation { id: tA; target: ep; property: "t"; easing.type: Easing.Linear }
    onShownChanged: {
        if (!Look.motionEnabled) { t = shown ? 1 : 0; return }
        tA.stop(); tA.from = t; tA.to = shown ? 1 : 0; tA.duration = Math.max(1, Math.round((shown ? 680 : 240) * Math.abs(tA.to - t))); tA.start()
    }
    function ease(p) { return 1 - Math.pow(1 - p, 4) }
    readonly property real et: Look.liquid ? Look.settle(t) : ease(t)
    function stg(i) { return ease(Math.max(0, Math.min(1, (t - i * 0.06) / 0.7))) }
    opacity: Math.min(1, et * 1.5)
    transform: Translate { x: (1 - ep.et) * -60 }

    NPal { id: pal; backgroundTone: surfaceGlass.backgroundTone; theme: "shell"; alpha: 0.93 }
    component Section: Item {
        id: sec
        property string title: ""
        property string sub: ""
        property string key: ""
        property string icon: ""
        property string glyph: ""
        property bool open: false
        property int order: 0
        default property alias content: inner.data
        width: col.width
        height: head.height + (open ? inner.implicitHeight + 14 : 0)
        clip: true
        Behavior on height { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(460); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } }
        opacity: ep.stg(sec.order); transform: Translate { x: (1 - ep.stg(sec.order)) * -30 }
        Rectangle { anchors.fill: parent; radius: Look.sq ? 0 : (22); color: Look.macMode ? (hm.containsMouse ? pal.cardHi : pal.card) : sec.open ? pal.card : (hm.containsMouse ? pal.card : Qt.rgba(1, 1, 1, 0.03))
            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(200) } } }
        Item {
            id: head
            width: parent.width; height: 58
            Item {
                x: 12; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36
                Blob { anchors.fill: parent; kind: !Look.macMode && sec.open ? Look.shape : "circle"; color: sec.open ? pal.primary : pal.container
                    SlowSpin { turn: 360; period: 30000; running: !Look.macMode && sec.open && ep.shown && !Look.lite } }
                MIcon { anchors.centerIn: parent; size: 17; name: sec.icon; glyph: sec.glyph; filled: sec.open; color: sec.open ? pal.inkPrimary : pal.inkContainer }
            }
            Column {
                x: 58; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 58 - 40
                Text { text: sec.title; color: pal.fg; font.family: Fonts.main; font.pixelSize: 14; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; text: sec.sub; color: pal.dim; font.family: Fonts.main; font.pixelSize: 11 }
            }
            MIcon { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; size: 20; name: "expand_more"; glyph: ""; color: pal.dim
                rotation: sec.open ? 180 : 0; Behavior on rotation { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Look.emph } } }
            MouseArea { id: hm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sec.open = !sec.open }
        }
        Column {
            id: inner
            x: 12; y: head.height
            width: parent.width - 24
            spacing: 8
            opacity: sec.open ? 1 : 0
            Behavior on opacity { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(300) } }
        }
    }
    component Switchy: Item {
        id: sw
        property string label: ""
        property bool on: false
        signal flipped(bool v)
        width: parent ? parent.width : 200; height: 36
        Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 60; elide: Text.ElideRight; text: sw.label; color: pal.fg; font.family: Fonts.main; font.pixelSize: 12 }
        Rectangle {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 46; height: 28; radius: Look.sq ? 0 : (14)
            color: sw.on ? pal.primary : pal.cardHi
            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(180) } }
            Rectangle {
                width: sw.on ? 20 : 14; height: width; radius: Look.sq ? 0 : (width / 2)
                anchors.verticalCenter: parent.verticalCenter
                x: sw.on ? parent.width - width - 4 : 7
                color: sw.on ? pal.inkPrimary : pal.dim
                MIcon {
                    visible: Look.switchIcons
                    anchors.centerIn: parent; size: parent.width - 4
                    name: sw.on ? "check" : "close"; glyph: sw.on ? "" : ""
                    color: sw.on ? pal.primary : pal.cardHi
                }
                Behavior on x { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                Behavior on width { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.flipped(!sw.on) }
        }
    }
    component Pills: Flow {
        id: pls
        property var options: []          // [[value, label], ...]
        property string current: ""
        signal chosen(string v)
        width: parent ? parent.width : 200
        spacing: 4
        Repeater {
            model: pls.options
            delegate: Rectangle {
                readonly property bool on: pls.current === modelData[0]
                width: pt.implicitWidth + 22; height: 30
                radius: Look.sq ? 0 : (on ? 15 : 9)
                color: on ? pal.primary : Look.macMode ? (pm.containsMouse ? pal.cardHi : pal.card) : (pm.containsMouse ? pal.cardHi : Qt.rgba(1, 1, 1, 0.05))
                Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(300); easing.type: Easing.OutBack; easing.overshoot: 1.6 } }
                Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(160) } }
                Text { id: pt; anchors.centerIn: parent; text: modelData[1]; color: parent.on ? pal.inkPrimary : pal.fg; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium }
                MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pls.chosen(modelData[0]) }
            }
        }
    }
    component Label: Text { color: pal.dim; font.family: Fonts.main; font.pixelSize: 11; topPadding: 4 }
    // ---------- the panel ----------
    Shadow { anchors.fill: bgr; radius: Look.sq ? 0 : (bgr.radius); on: Look.shadows && Look.shadowPanels; opacity: Look.golden ? Look.glassOpacity : 1 }
    Rectangle {
        id: bgr
        anchors.fill: parent
        radius: Look.sq ? 0 : (28)
        ShellGlass { id: surfaceGlass; dark: Look.macMode ? !Look.macLight : !Look.golden || !pal.light; materialRole: "menu" }
        color: pal.surface
        border.width: Look.golden && surfaceGlass.painted ? 0 : 1; border.color: pal.line
        MouseArea { anchors.fill: parent }     // clicks here do not deselect the widget
    }
    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 14
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: col
            width: parent.width
            spacing: 8

            // ---- header
            Item {
                width: parent.width; height: 52
                opacity: ep.stg(0); transform: Translate { x: (1 - ep.stg(0)) * -30 }
                Item {
                    width: 44; height: 44; anchors.verticalCenter: parent.verticalCenter
                    Blob { anchors.fill: parent; kind: Look.shape; color: pal.primary
                        SlowSpin { turn: 360; period: 24000; running: ep.shown && !Look.lite } }
                    MIcon { anchors.centerIn: parent; size: 20; name: "edit"; glyph: ""; filled: true; color: pal.inkPrimary }
                }
                Column {
                    x: 56; anchors.verticalCenter: parent.verticalCenter
                    Text { text: Tr.t("Edit mode"); color: pal.fg; font.family: Fonts.title; font.pixelSize: 17; font.weight: Font.DemiBold }
                    Text { text: Tr.t("Customize your desktop"); color: pal.dim; font.family: Fonts.main; font.pixelSize: 11 }
                }
                Rectangle {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; radius: Look.sq ? 0 : (dm.pressed ? 12 : 20)
                    color: dm.containsMouse ? pal.primary : pal.card
                    Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(200) } }
                    MIcon { anchors.centerIn: parent; size: 20; name: "check"; glyph: ""; color: dm.containsMouse ? pal.inkPrimary : pal.fg }
                    MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ep.root.finishEditing() }
                }
            }

            // ---- widgets
            Section {
                id: secWidgets
                key: "widgets"
                order: 1
                open: true
                icon: "widgets"; glyph: ""; title: Tr.t("Widgets")
                sub: {
                    if (!ep.root) return ""
                    let n = 0; const c = ep.root.catalog
                    for (let i = 0; i < c.length; i++) if (ep.root.enabledOf(c[i].id)) n++
                    return n + " / " + c.length + Tr.t(" on  ·  click to add, × to remove")
                }
                // V4.93: tiles, three in a row (15 widgets: the ones that were nearly the same are one now, with styles)
                Grid {
                    width: parent.width
                    columns: 3
                    spacing: 6
                    Repeater {
                        model: ep.root ? ep.root.catalog : []
                        delegate: Rectangle {
                            id: wc
                            required property var modelData
                            readonly property bool on: ep.root.enabledOf(modelData.id)
                            readonly property bool picked: ep.ed.sel === modelData.id || (ep.ed.sel !== "" && ep.root.famOf(ep.ed.sel) === modelData.id)
                            width: (parent.width - 12) / 3; height: 70
                            radius: Look.sq ? 0 : (wc.on ? 20 : 14)
                            color: wc.picked ? pal.primary : Look.macMode ? (wm.containsMouse ? pal.cardHi : pal.card) : (wc.on ? pal.container : (wm.containsMouse ? pal.cardHi : Qt.rgba(1, 1, 1, 0.05)))
                            Behavior on radius { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(320); easing.type: Easing.OutBack; easing.overshoot: 1.5 } }
                            Behavior on color { enabled: Look.motionEnabled; ColorAnimation { duration: Look.motionDuration(180) } }
                            scale: wm.pressed ? 0.94 : 1
                            Behavior on scale { enabled: Look.motionEnabled; NumberAnimation { duration: Look.motionDuration(140) } }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 14; text: wc.modelData.icon; font.family: Fonts.icons; font.pixelSize: 19
                                color: wc.picked ? pal.inkPrimary : (wc.on ? pal.inkContainer : pal.fg) }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 43; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                text: Tr.t(wc.modelData.name); font.family: Fonts.main; font.pixelSize: 11
                                color: wc.picked ? pal.inkPrimary : (wc.on ? pal.inkContainer : pal.fg) }
                            MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ep.ed.pick(wc.modelData.id) }
                            // on: a small × in the corner takes it away
                            Rectangle {
                                visible: wc.on
                                x: parent.width - 22; y: 4
                                width: 18; height: 18; radius: Look.sq ? 0 : (9)
                                color: xm.containsMouse ? Qt.rgba(1, 0.4, 0.4, 0.55) : (wc.picked ? Qt.rgba(0, 0, 0, 0.15) : Qt.rgba(1, 1, 1, 0.12))
                                MIcon { anchors.centerIn: parent; size: 11; name: "close"; glyph: "\uf00d"; color: wc.picked ? pal.inkPrimary : pal.inkContainer }
                                MouseArea { id: xm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { ep.root.removeWidget(wc.modelData.id); if (wc.picked) ep.ed.sel = "" } }
                            }
                        }
                    }
                }
            }
            // ---- the visualizer (cava)
            Section {
                id: viz
                key: "visualizer"
                order: 4
                readonly property var w: ep.root && ep.root.wins["visualizer"] ? ep.root.wins["visualizer"] : null
                readonly property bool vOn: ep.root ? ep.root.enabledOf("visualizer") : false
                icon: "graphic_eq"; glyph: ""; title: Tr.t("Visualizer")
                sub: vOn ? ((viz.w && viz.w.flp ? Tr.t("Top") : Tr.t("Bottom")) + "  ·  " + (ep.root ? ep.root.styleOf("visualizer") : "")) : Tr.t("Off")
                Switchy { label: Tr.t("On"); on: viz.vOn; onFlipped: function(v) { if (v) ep.root.addWidget("visualizer"); else ep.root.removeWidget("visualizer") } }
                Label { text: Tr.t("Screen edge") }
                Pills { options: [["bottom", "Bottom"], ["top", "Top"]]; current: viz.w && viz.w.flp ? "top" : "bottom"
                    onChosen: function(v) {
                        const w = viz.w; if (!w) return
                        w.flp = v === "top"; w.py = v === "top" ? 0 : ep.root.sh - w.fh
                        ep.root.wset("visualizer", "flip", w.flp ? "on" : "off"); ep.root.saveGeom("visualizer")
                    } }
                Label { text: Tr.t("Style") }
                Pills { options: [["bars", "Bars"], ["mirror", "Mirror"], ["wave", "Wave"], ["dots", "Dots"], ["liquid", "Liquid"], ["orb", "Orb"]]; current: ep.root ? ep.root.styleOf("visualizer") : "bars"
                    onChosen: function(v) { ep.root.setStyle("visualizer", v) } }
                Label { text: Tr.t("Colors") }
                Pills { options: [["accent", "Theme"], ["gradient", "Gradient"], ["rainbow", "Rainbow"], ["mono", "Mono"]]
                    current: ep.root ? ep.root.optOf("visualizer", "color", "accent") : "accent"
                    onChosen: function(v) { ep.root.setOpt("visualizer", "color", v) } }
                Label { text: Tr.t("Bars") }
                Pills { options: [["16", "16"], ["32", "32"], ["48", "48"], ["64", "64"]]
                    current: ep.root ? String(ep.root.optOf("visualizer", "bars", 64)) : "64"
                    onChosen: function(v) { ep.root.setOpt("visualizer", "bars", v) } }
                Label { text: Tr.t("How high they go") }
                Pills { options: [["1", "Calm"], ["1.4", "Normal"], ["2", "High"], ["2.8", "Max"]]
                    current: ep.root ? String(ep.root.optOf("visualizer", "gain", "1.4")) : "1.4"
                    onChosen: function(v) { ep.root.setOpt("visualizer", "gain", v) } }
                Label { text: Tr.t("Bar ends") }
                Pills { options: [["square", "Square"], ["rounded", "Rounded"], ["pill", "Pill"]]
                    current: ep.root ? ep.root.optOf("visualizer", "shape", "square") : "square"
                    onChosen: function(v) { ep.root.setOpt("visualizer", "shape", v) } }
                Label { text: Tr.t("Space between") }
                Pills { options: [["thin", "Thin"], ["normal", "Normal"], ["wide", "Wide"]]
                    current: ep.root ? ep.root.optOf("visualizer", "gap", "normal") : "normal"
                    onChosen: function(v) { ep.root.setOpt("visualizer", "gap", v) } }
                Label { text: Tr.t("Height  ·  ") + Math.round(viz.w ? viz.w.fh : 180) + Tr.t(" px") }
                Item {
                    width: parent.width; height: 30
                    readonly property real f: viz.w ? Math.max(0, Math.min(1, (viz.w.fh - 60) / 640)) : 0.2
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 10; radius: Look.sq ? 0 : (5); color: pal.cardHi }
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Math.max(10, parent.width * parent.f); height: 10; radius: Look.sq ? 0 : (5); color: pal.primary }
                    Rectangle { x: parent.width * parent.f - 2; anchors.verticalCenter: parent.verticalCenter; width: 4; height: 24; radius: Look.sq ? 0 : (2); color: pal.primary }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        function set(x) {
                            const w = viz.w; if (!w) return
                            const h = Math.round(60 + Math.max(0, Math.min(1, x / width)) * 640)
                            w.fh = h; if (!w.flp) w.py = ep.root.sh - h
                        }
                        onPressed: function(m) { set(m.x) }
                        onPositionChanged: function(m) { if (pressed) set(m.x) }
                        onReleased: ep.root.saveGeom("visualizer")
                    }
                }
            }
        }
    }
}
