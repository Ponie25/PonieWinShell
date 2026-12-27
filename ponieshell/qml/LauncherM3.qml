import PonieShell.Backend 1.0
import QtQuick

// The DarkShadow Launcher in Material 3 Expressive (V4.90, V4.91), in three styles (Settings > Launcher, the gear):
//   Drawer     before you type: the apps you use most as big icons, filter chips (Favorites, Internet, Media ...)
//              and all your apps A to Z in a grid; while you type: what it found, in groups
//   Spotlight  only the search bar and a list under it that grows and shrinks with what it finds
//   Side sheet the drawer as a tall panel at the left edge of the screen
// It opens out of its search bar: the card unfolds downward from it (a side sheet slides in from the edge), then
// its rows come in one after another; it folds back up when it closes. Your theme's colors, the icon style and
// shape of Edit mode > Icons. The search, the keys and what it finds are Launcher.qml's; this file only draws them.
Item {
    id: m3
    required property var ln
    property var pal: null
    width: ln.host.screenW; height: ln.host.screenH
    x: -ln.cropX; y: -ln.cropY

    readonly property alias card: card
    readonly property alias input: input
    readonly property bool home: ln.query.trim() === ""
    readonly property bool spot: ln.lay === "spotlight"
    readonly property bool side: ln.lay === "side"
    readonly property bool drawer: !spot          // the drawer's grid (Drawer, Side sheet) before you type
    readonly property real w0: ln.rs.width || 620
    readonly property real cw: side ? Math.max(440, Math.min(560, w0 - 120)) : (spot ? Math.max(560, Math.min(1000, w0 + 40)) : Math.max(640, Math.min(1100, w0 + 100)))
    readonly property int cols: side ? 4 : Math.max(4, Math.floor((cw - 28) / 104))
    readonly property real rowH: 60
    readonly property real cellW: (gridV.width) / cols
    readonly property real cellH: 104
    // Scale only the artwork around its center. Keep the original slots and hit areas.
    readonly property real iconScale: ln.rs.icon_scale / 100
    // Rows limits search results, independently of the home grid and the
    // full-height side sheet. Leave room for group headers and sums.
    readonly property real chromeH: 14 + 60 + 10 + 46
    readonly property real availableH: Math.max(0, height - chromeH - (side || ln.where === "center" ? 24 : 64 + 12))
    readonly property real groupH: 30
    readonly property real sumH: 76
    readonly property real rowsH: {
        let extra = 0
        for (let i = 0; i < Math.min(ln.nlines, ln.results.length); ++i) {
            const item = ln.results[i]
            if (i === 0 || ln.results[i - 1].kind !== item.kind) extra += groupH
            if (item.kind === "calc") extra += sumH - rowH
        }
        return Math.min(availableH, ln.nlines * rowH + Math.max(40, extra))
    }
    readonly property real spotH: ln.results.length === 0 ? (home ? 0 : Math.min(rowsH, 130))
        : Math.min(rowsH, listV.contentHeight + 6)
    // The favorites strip, filters and one complete grid row must fit even
    // when a three-row search is selected. Keep the grid's original pitch.
    readonly property real gridH: Math.min(availableH, Math.max(ln.nlines * 58 + 40, 122 + 4 + 40 + 8 + cellH))
    readonly property real bodyH: side ? availableH : spot ? spotH : home ? gridH : rowsH
    readonly property real listH: side ? rowsH : bodyH
    readonly property real cardH: chromeH + bodyH
    readonly property bool showFreq: drawer && home && ln.cat === "" && freq.length > 0
    // the apps you use most (or your favorites first): big icons above everything
    readonly property var freq: home ? ln.freqList.slice(0, cols) : []

    // ---------- opening and closing ----------
    // p: 0 closed .. 1 open. In on Material's emphasized-decelerate curve, out on emphasized-accelerate (faster). It
    // starts a moment after the window is on the screen (else its first frames were lost and it simply popped up).
    property real p: 0
    readonly property real cp: Math.max(0, Math.min(1, (p - 0.28) / 0.72))     // the content, after the card
    NumberAnimation { id: pA; target: m3; property: "p"; easing.type: Easing.BezierSpline }
    Timer { id: goT; interval: 24
        onTriggered: { pA.stop(); pA.from = m3.p; pA.to = 1; pA.duration = Look.motionDuration(560); pA.easing.bezierCurve = Look.decel; pA.start() } }
    Connections {
        target: ln
        function onOpenChanged() {
            if (!Look.motionEnabled) {
                goT.stop()
                pA.stop()
                m3.p = ln.open ? 1 : 0
                return
            }
            if (ln.open) { goT.restart(); return }
            goT.stop(); pA.stop(); pA.from = m3.p; pA.to = 0; pA.duration = Look.motionDuration(230); pA.easing.bezierCurve = Look.accel; pA.start()
        }
    }
    // the card's height animates when Spotlight's list grows or shrinks
    property real bodyShown: bodyH
    function itemDuration(ms) { return Look.golden ? Look.motionDuration(ms) : ms }
    Behavior on bodyShown { enabled: m3.spot && m3.p > 0.99 && Look.motionEnabled; NumberAnimation { duration: m3.itemDuration(260); easing.type: Easing.OutCubic } }
    readonly property real headH: 88

    Rectangle {
        id: card
        ShellGlass {
            id: searchGlass
            materialRole: Look.golden ? "night" : "regular"
            sampleInk: !Look.golden
            dark: !m3.pal.light
            on: Look.liquid && ln.rs.transparency !== false
            opacity: Look.golden ? m3.pal.a : Look.glassOpacity
        }
        Frame { }      // V4.98 Minimal mode
        readonly property real fullH: m3.chromeH + Math.min(m3.availableH, m3.bodyShown)
        width: m3.cw
        // it unfolds from its search bar (a side sheet is full height and slides in instead)
        height: m3.side ? fullH : m3.headH + (fullH - m3.headH) * m3.p
        // centered on the full card's spot, so it does not jump when it is done
        // Spotlight: placed for its tallest list, so its bar stays put while the list grows and shrinks under it
        readonly property real placeH: m3.spot && ln.where !== "bottom" ? m3.chromeH + m3.rowsH : fullH
        readonly property real y0: ln.where === "top" ? 64 : (ln.where === "bottom" ? m3.height - fullH - 64 : (m3.height - placeH) / 2)
        x: m3.side ? 12 - (m3.cw + 40) * (1 - m3.p) : (m3.width - width) / 2
        y: m3.side ? 12 : (ln.where === "bottom" ? y0 + fullH - height : y0) + (1 - m3.p) * (ln.where === "bottom" ? 14 : -14)
        radius: Look.golden ? 35.3 : Look.sq ? 0 : (34)
        clip: true
        color: m3.pal.surface
        border.width: Look.golden && searchGlass.painted ? 0 : 1; border.color: m3.pal.line
        opacity: Math.min(1, m3.p * 3.5)
        scale: m3.side ? 1 : Look.glassSprings ? Look.popoverScale(m3.p, width) : 0.95 + 0.05 * m3.p
        transformOrigin: ln.where === "bottom" ? Item.Bottom : Item.Top
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: { ln.ctx = null; ln.qs = false } }

        // RustyMacOS pops.rs draw_head, joined field and list on one Night lens.
        Rectangle {
            visible: Look.golden && m3.bodyH > 0
            x: 12; y: 86; width: parent.width - 24; height: 1
            color: Qt.rgba(1, 1, 1, 0.12)
        }
        // ---------- the search bar ----------
        Rectangle {
            id: bar
            readonly property real full: Look.golden ? parent.width : parent.width - 28
            x: (parent.width - width) / 2
            // a card that grows up from the bottom keeps its bar at the top all the same
            y: Look.golden ? 0 : 14
            width: full * (0.9 + 0.1 * m3.p)
            height: Look.golden ? 86.5 : 60; radius: Look.sq ? 0 : (30)
            color: Look.golden ? "transparent" : input.activeFocus ? m3.pal.cardHi : m3.pal.card
            Behavior on color { ColorAnimation { duration: m3.itemDuration(200) } }
            MIcon { id: lead; x: Look.golden ? 32 : 20; anchors.verticalCenter: parent.verticalCenter; size: Look.golden ? 24 : 22; name: "search"; glyph: ""; color: Look.golden ? m3.pal.fg : m3.pal.primary
                rotation: Look.golden || m3.home ? 0 : -12; Behavior on rotation { NumberAnimation { duration: m3.itemDuration(300); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } } }
            TextInput {
                id: input
                x: Look.golden ? 74 : 56; width: parent.width - x - tools.width - (Look.golden ? 32 : 14); anchors.verticalCenter: parent.verticalCenter
                text: ln.query
                color: m3.pal.fg; selectionColor: m3.pal.primary; selectedTextColor: m3.pal.inkPrimary
                font.family: Fonts.main; font.pixelSize: Look.golden ? 22 : 17; font.weight: Look.golden ? 440 : Font.Normal
                clip: true
                onTextChanged: { if (text !== ln.query) { ln.query = text; if (activeFocus) Sfx.play("type") } }
                Keys.onPressed: function(e) { ln.keyNav(e, input) }
                Text { visible: input.text.length === 0; anchors.verticalCenter: parent.verticalCenter
                    text: Look.golden ? Tr.t("Search") : Tr.t("Search apps, files, sums and the web  ·  : for emoji"); font: input.font; color: Look.golden ? Qt.rgba(1, 1, 1, 0.60) : m3.pal.dim }
            }
            Row {
                id: tools
                anchors.right: parent.right; anchors.rightMargin: Look.golden ? 24 : 8; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                RoundBtn { visible: !m3.home; sym: "close"; glyph: ""; onPicked: { ln.query = ""; input.forceActiveFocus() } }
                RoundBtn { sym: "tune"; glyph: ""; on: ln.qs; spin: ln.qs; onPicked: { ln.ctx = null; ln.qs = !ln.qs } }
            }
        }

        // ---------- before you type ----------
        Item {
            id: homeV
            x: 14; y: 84 + (1 - m3.cp) * 18; width: parent.width - 28; height: m3.bodyH
            visible: m3.drawer && opacity > 0.01
            opacity: (m3.home ? 1 : 0) * m3.cp
            Behavior on opacity { enabled: m3.p > 0.99; NumberAnimation { duration: m3.itemDuration(160) } }

            // the apps you use most
            Item {
                id: freqBox
                width: parent.width; height: m3.showFreq ? 122 : 0
                clip: true
                Behavior on height { NumberAnimation { duration: m3.itemDuration(300); easing.type: Easing.OutCubic } }
                Text { x: 8; y: 4; text: ln.favs.length > 0 ? Tr.t("Favorites and most used") : Tr.t("Most used"); color: m3.pal.primary
                    font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                Row {
                    y: 24
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 0
                    Repeater {
                        model: m3.freq
                        delegate: Item {
                            id: fq
                            required property var modelData
                            required property int index
                            width: 104; height: 96
                            opacity: 0; scale: 0.6
                            Component.onCompleted: fqIn.start()
                            SequentialAnimation { id: fqIn
                                PauseAnimation { duration: m3.itemDuration(60 + fq.index * 40) }
                                ParallelAnimation {
                                    NumberAnimation { target: fq; property: "opacity"; to: 1; duration: m3.itemDuration(220) }
                                    NumberAnimation { target: fq; property: "scale"; to: 1; duration: m3.itemDuration(420); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.8 } } }
                            Rectangle { anchors.fill: parent; anchors.margins: 2; radius: Look.sq ? 0 : (26); color: fqm.containsMouse ? m3.pal.card : "transparent"
                                Behavior on color { ColorAnimation { duration: m3.itemDuration(140) } } }
                            AppIcon {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 8
                                size: 56
                                scale: m3.iconScale
                                name: fq.modelData.entry ? (fq.modelData.entry.icon || "") : ""
                                keys: [fq.modelData.id, fq.modelData.name]
                                look: ln.iLook; shape: ln.iShape !== "" ? ln.iShape : "cookie"
                                colors: m3.pal
                                active: true
                                hover: fqm.containsMouse; pressed: fqm.pressed
                            }
                            Text { x: 4; y: 70; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                text: fq.modelData.name; color: m3.pal.fg; font.family: Fonts.main; font.pixelSize: 12 }
                            Rectangle { visible: ln.isFav(fq.modelData.id); x: parent.width / 2 + 16; y: 6; width: 18; height: 18; radius: Look.sq ? 0 : (9); color: m3.pal.primary
                                MIcon { anchors.centerIn: parent; size: 11; name: "star"; glyph: ""; color: m3.pal.inkPrimary; filled: true } }
                            MouseArea { id: fqm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: function(m) { if (m.button === Qt.RightButton) ln.menuFor(fq.modelData, mapToItem(card, m.x, m.y)); else ln.activate(fq.modelData) } }
                        }
                    }
                }
            }

            // filter chips
            Flickable {
                id: chips
                y: freqBox.height + 4
                width: parent.width; height: 40
                contentWidth: chipRow.width; contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick
                WheelHandler { onWheel: function(e) { chips.contentX = Math.max(0, Math.min(chips.contentWidth - chips.width, chips.contentX - (e.angleDelta.y + e.angleDelta.x) * 0.6)) } }
                Row {
                    id: chipRow
                    x: 4
                    spacing: 8
                    Repeater {
                        model: ln.cats
                        delegate: Rectangle {
                            id: ch
                            required property var modelData
                            readonly property bool on: ln.cat === modelData.id
                            height: 34; width: chT.implicitWidth + (on ? 50 : 30)
                            radius: Look.sq ? 0 : (on ? 12 : 17)
                            color: on ? m3.pal.container : (chm.containsMouse ? m3.pal.card : "transparent")
                            border.width: on ? 0 : 1; border.color: Qt.rgba(1, 1, 1, 0.14)
                            Behavior on radius { NumberAnimation { duration: m3.itemDuration(300); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.6 } }
                            Behavior on width { NumberAnimation { duration: m3.itemDuration(220); easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: m3.itemDuration(160) } }
                            MIcon { visible: ch.on; x: 12; anchors.verticalCenter: parent.verticalCenter; size: 16; name: "check"; glyph: ""; color: m3.pal.inkContainer }
                            Text { id: chT; x: ch.on ? 34 : 15; anchors.verticalCenter: parent.verticalCenter; text: Tr.t(ch.modelData.name)
                                color: ch.on ? m3.pal.inkContainer : m3.pal.fg; font.family: Fonts.main; font.pixelSize: 13; font.weight: ch.on ? Font.DemiBold : Font.Normal
                                Behavior on x { NumberAnimation { duration: m3.itemDuration(220); easing.type: Easing.OutCubic } } }
                            MouseArea { id: chm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { ln.cat = ch.on ? "" : ch.modelData.id; input.forceActiveFocus() } }
                        }
                    }
                }
            }

            // all the apps
            GridView {
                id: gridV
                y: chips.y + chips.height + 8
                width: parent.width; height: Math.max(0, parent.height - y)
                clip: true
                interactive: false
                cellWidth: m3.cellW; cellHeight: m3.cellH
                model: m3.home && m3.drawer ? ln.results : []
                currentIndex: ln.cur
                highlightFollowsCurrentItem: true
                highlightMoveDuration: 0
                boundsBehavior: Flickable.StopAtBounds
                NumberAnimation { id: gridA; target: gridV; property: "contentY"; duration: m3.itemDuration(320); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1] }
                WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; onWheel: function(e) { ln.wheel(gridV, gridA, e, false) } }
                highlight: Item {
                    z: 0
                    Rectangle { anchors.fill: parent; anchors.margins: 3; radius: Look.sq ? 0 : (28); color: m3.pal.container
                        border.width: 2; border.color: Qt.rgba(m3.pal.primary.r, m3.pal.primary.g, m3.pal.primary.b, 0.55) }
                    Behavior on x { NumberAnimation { duration: m3.itemDuration(220); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.1 } }
                    Behavior on y { NumberAnimation { duration: m3.itemDuration(220); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.1 } }
                }
                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property bool sel: index === ln.cur
                    width: m3.cellW; height: m3.cellH
                    opacity: 0; scale: 0.82
                    Component.onCompleted: cIn.start()
                    SequentialAnimation { id: cIn
                        // a ripple from the top left corner of what you see (a row scrolled into view comes in at once)
                        PauseAnimation { duration: m3.itemDuration(Math.min(12, cell.index % m3.cols + Math.max(0, Math.floor(cell.index / m3.cols) - Math.floor(gridV.contentY / m3.cellH))) * 20) }
                        ParallelAnimation {
                            NumberAnimation { target: cell; property: "opacity"; to: 1; duration: m3.itemDuration(200) }
                            NumberAnimation { target: cell; property: "scale"; to: 1; duration: m3.itemDuration(340); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.5 } } }
                    AppIcon {
                        anchors.horizontalCenter: parent.horizontalCenter; y: 12
                        size: 48
                        scale: m3.iconScale
                        name: cell.modelData.entry ? (cell.modelData.entry.icon || "") : ""
                        keys: [cell.modelData.id, cell.modelData.name]
                        look: ln.iLook; shape: ln.iShape
                        colors: m3.pal
                        hover: cell.sel; pressed: cm.pressed
                    }
                    Text { x: 6; y: 68; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap; lineHeight: 0.9
                        text: cell.modelData.name; color: cell.sel ? m3.pal.inkContainer : m3.pal.fg
                        font.family: Fonts.main; font.pixelSize: 12; font.weight: cell.sel ? Font.DemiBold : Font.Normal }
                    MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPositionChanged: function(m) { if (!ln.pointerMoved(cm, m)) return; ln.noScroll = true; ln.cur = cell.index; ln.noScroll = false }
                        onClicked: function(m) { if (m.button === Qt.RightButton) ln.menuFor(cell.modelData, mapToItem(card, m.x, m.y)); else ln.activate(cell.modelData) } }
                }
            }
            Text { visible: m3.home && ln.results.length === 0; anchors.centerIn: gridV; text: Tr.t("No apps here"); color: m3.pal.dim
                font.family: Fonts.main; font.pixelSize: 14 }
        }

        // ---------- while you type ----------
        ListView {
            id: listV
            x: Look.golden ? 12 : 14; y: (Look.golden ? 86.5 : 84) + (1 - m3.cp) * 18; width: parent.width - 2 * x; height: m3.listH
            visible: opacity > 0.01
            opacity: (m3.home && m3.drawer ? 0 : 1) * m3.cp
            Behavior on opacity { enabled: m3.p > 0.99; NumberAnimation { duration: m3.itemDuration(160) } }
            clip: true
            interactive: false
            model: m3.home && m3.drawer ? [] : ln.results
            currentIndex: ln.cur
            highlightFollowsCurrentItem: true
            highlightMoveDuration: 0
            boundsBehavior: Flickable.StopAtBounds
            NumberAnimation { id: listA; target: listV; property: "contentY"; duration: m3.itemDuration(300); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1] }
            WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; onWheel: function(e) { ln.wheel(listV, listA, e, false) } }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool sel: index === ln.cur
                readonly property bool sum: modelData.kind === "calc"
                readonly property bool emo: modelData.kind === "emoji"
                // the groups: a small title over the first of each kind (a sum, apps, files, the web)
                readonly property bool first: index === 0 || ln.results[index - 1].kind !== modelData.kind
                readonly property real head: first ? m3.groupH : 0
                width: listV.width; height: head + (sum ? m3.sumH : m3.rowH)
                Text { visible: row.first; x: 12; y: 9; text: Tr.t(m3.home ? "Suggested" : ln.groupName(row.modelData.kind)); color: m3.pal.primary
                    font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                // the chosen one: a tonal pill that comes in from its middle
                Rectangle {
                    y: row.head + (Look.golden ? 1 : 2); height: parent.height - row.head - (Look.golden ? 2 : 4)
                    width: row.sel ? parent.width : parent.width * 0.6
                    x: (parent.width - width) / 2
                    radius: Look.golden ? 25 : Look.sq ? 0 : (height / 2 > 28 ? 28 : height / 2)
                    color: Look.golden ? Qt.rgba(1, 1, 1, 0.10) : m3.pal.container
                    opacity: row.sel ? 1 : 0
                    Behavior on width { NumberAnimation { duration: m3.itemDuration(260); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.2 } }
                    Behavior on opacity { NumberAnimation { duration: m3.itemDuration(140) } }
                }
                Rectangle { y: row.head + (Look.golden ? 1 : 2); height: parent.height - row.head - (Look.golden ? 2 : 4); width: parent.width; radius: Look.golden ? 25 : Look.sq ? 0 : (28)
                    color: rowM.containsMouse && !row.sel ? (Look.golden ? Qt.rgba(1, 1, 1, 0.10) : m3.pal.card) : "transparent" }
                opacity: 0
                property real slide: 16
                transform: Translate { y: row.slide }
                Component.onCompleted: rIn.start()
                SequentialAnimation { id: rIn
                    PauseAnimation { duration: m3.itemDuration(Math.max(0, Math.min(10, row.index - Math.floor(listV.contentY / m3.rowH))) * 22) }
                    ParallelAnimation {
                        NumberAnimation { target: row; property: "opacity"; to: 1; duration: m3.itemDuration(200) }
                        NumberAnimation { target: row; property: "slide"; to: 0; duration: m3.itemDuration(340); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack); easing.overshoot: 1.3 } } }

                // the icon: the app's own, a folder or file, a globe, an = for a sum
                Item {
                    id: lead2
                    // V5.05: one column for every row (the chosen one no longer steps 4 px to the right)
                    x: Look.golden ? 25.5 - listV.x : 12; y: row.head + (parent.height - row.head - height) / 2
                    width: Look.golden ? 36 : 52; height: Look.golden ? 36 : row.sum ? 52 : 40
                    // an emoji: itself, large, on a tonal circle
                    Rectangle {
                        visible: row.emo
                        anchors.centerIn: parent; width: 40; height: 40; radius: Look.sq ? 0 : (width / 2)
                        color: row.sel ? m3.pal.primary : m3.pal.card
                        Text { anchors.centerIn: parent; text: row.modelData.val || ""; font.pixelSize: 24; font.family: "Noto Color Emoji" }
                    }
                    AppIcon {
                        visible: !row.sum && !row.emo && ln.icons
                        anchors.centerIn: parent
                        size: Look.golden ? 36 : 40
                        scale: row.modelData.kind === "app" ? m3.iconScale : 1
                        name: row.modelData.kind === "app" ? (row.modelData.entry ? (row.modelData.entry.icon || "") : "")
                              : (row.modelData.kind === "web" ? "web-browser" : (row.modelData.dir ? "folder" : ln.fileIcon(row.modelData)))
                        keys: row.modelData.kind === "app" ? [row.modelData.id, row.modelData.name] : []
                        look: row.modelData.kind === "app" ? ln.iLook : "original"
                        shape: row.modelData.kind === "app" ? ln.iShape : ""
                        colors: m3.pal
                        hover: row.sel
                    }
                    Rectangle {
                        visible: row.sum
                        anchors.fill: parent; radius: Look.golden ? 8.5 : Look.sq ? 0 : (18)
                        color: m3.pal.primary
                        Text { anchors.centerIn: parent; text: "="; color: Look.golden ? "white" : m3.pal.inkPrimary; font.family: Fonts.main; font.pixelSize: Look.golden ? 18 : 26; font.weight: Font.Bold }
                    }
                }
                Column {
                    x: Look.golden ? 79.5 - listV.x : lead2.x + lead2.width + 16
                    width: parent.width - x - acts.width - 18
                    y: row.head + (parent.height - row.head - height) / 2
                    spacing: 1
                    Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.name
                        color: !Look.golden && row.sel ? m3.pal.inkContainer : m3.pal.fg
                        font.family: Fonts.main; font.pixelSize: row.sum ? 24 : Look.golden ? Math.round(16.3) : 15; font.weight: Look.golden ? 520 : row.sum ? Font.DemiBold : (row.sel ? Font.DemiBold : Font.Medium) }
                    Text { visible: text !== ""; width: parent.width; elide: Text.ElideMiddle; text: row.modelData.sub || ""
                        color: !Look.golden && row.sel ? Qt.rgba(m3.pal.inkContainer.r, m3.pal.inkContainer.g, m3.pal.inkContainer.b, 0.75) : m3.pal.dim
                        font.family: Fonts.main; font.pixelSize: Look.golden ? Math.round(14.4) : 12; font.weight: Look.golden ? 440 : Font.Normal }
                }
                // the chosen one's buttons (or a star for a favorite)
                Row {
                    id: acts
                    anchors.right: parent.right; anchors.rightMargin: 10
                    y: row.head + (parent.height - row.head - height) / 2; height: 32
                    spacing: 2
                    MIcon { visible: !row.sel && row.modelData.kind === "app" && ln.isFav(row.modelData.id); anchors.verticalCenter: parent.verticalCenter
                        size: 16; name: "star"; glyph: ""; color: m3.pal.primary; filled: true }
                    RoundBtn { visible: row.sel && row.modelData.kind === "app"; small: true; sym: "star"; glyph: ""; on: ln.isFav(row.modelData.id); fill: ln.isFav(row.modelData.id)
                        tip: ln.isFav(row.modelData.id) ? Tr.t("Remove from favorites") : Tr.t("Add to favorites"); onPicked: ln.toggleFav(row.modelData) }
                    RoundBtn { visible: row.sel && row.modelData.kind === "app"; small: true; sym: "keep"; glyph: ""; on: ln.onDock(row.modelData); fill: ln.onDock(row.modelData)
                        tip: ln.onDock(row.modelData) ? Tr.t("Unpin from the dock") : Tr.t("Pin to the dock"); onPicked: ln.togglePin(row.modelData) }
                    RoundBtn { visible: row.sel && row.modelData.kind === "file"; small: true; sym: "folder_open"; glyph: ""
                        tip: Tr.t("Open its folder"); onPicked: { LauncherBackend.openFile(row.modelData.path, true); ln.closePanel() } }
                    Rectangle {
                        visible: row.sel
                        anchors.verticalCenter: parent.verticalCenter
                        width: enterT.implicitWidth + 22; height: 30; radius: Look.sq ? 0 : (15)
                        color: m3.pal.primary
                        Text { id: enterT; anchors.centerIn: parent; text: row.sum || row.emo ? Tr.t("Copy") + "  ↵" : Tr.t("Open") + "  ↵"
                            color: m3.pal.inkPrimary; font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.DemiBold }
                    }
                }
                MouseArea { id: rowM; anchors.fill: parent; anchors.topMargin: row.head; z: -1; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPositionChanged: function(m) { if (!ln.pointerMoved(rowM, m)) return; ln.noScroll = true; ln.cur = row.index; ln.noScroll = false }
                    onClicked: function(m) { if (m.button === Qt.RightButton) ln.menuFor(row.modelData, mapToItem(card, m.x, m.y)); else ln.activate(row.modelData) } }
            }
        }
        Column {
            visible: !m3.home && ln.results.length === 0
            opacity: m3.cp
            anchors.horizontalCenter: parent.horizontalCenter; y: 84 + m3.listH / 2 - 40
            spacing: 10
            Blob { anchors.horizontalCenter: parent.horizontalCenter; width: 56; height: 56; kind: "cookie"; color: m3.pal.container }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Tr.t("Nothing found"); color: m3.pal.dim; font.family: Fonts.main; font.pixelSize: 14 }
        }

        // ---------- the keys ----------
        Row {
            x: 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 14
            opacity: m3.cp
            spacing: 14
            Repeater {
                model: m3.home && m3.drawer ? (m3.side ? [["↵", "Open"], ["← ↑ ↓ →", "Move"], ["Ctrl D", "Favorite"]]
                                                       : [["↵", "Open"], ["← ↑ ↓ →", "Move"], ["Ctrl D", "Favorite"], ["/", "Files"], ["2+2", "Sums"]])
                               : [["↵", "Open"], ["↑ ↓", "Move"], ["Ctrl D", "Favorite"], ["Esc", "Close"]]
                delegate: Row {
                    required property var modelData
                    spacing: 6
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: kt.implicitWidth + 12; height: 20; radius: Look.sq ? 0 : (6); color: m3.pal.card
                        Text { id: kt; anchors.centerIn: parent; text: modelData[0]; color: m3.pal.fg; font.family: Fonts.main; font.pixelSize: 10; font.weight: Font.DemiBold } }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: Tr.t(modelData[1]); color: m3.pal.dim; font.family: Fonts.main; font.pixelSize: 11 }
                }
            }
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 16
            opacity: m3.cp
            text: m3.home && m3.drawer ? ln.results.length + " " + Tr.t("apps") : ln.results.length + " " + Tr.t("found")
            color: m3.pal.dim; font.family: Fonts.main; font.pixelSize: 11
        }
    }

    // keep the chosen one in sight (the keys move it)
    function follow() {
        if (home && drawer) {
            const y = Math.floor(ln.cur / cols) * cellH, base = gridA.running ? gridA.to : gridV.contentY
            if (y < base) ln.glide(gridV, gridA, y)
            else if (y + cellH > base + gridV.height) ln.glide(gridV, gridA, y + cellH - gridV.height)
        } else {
            // V4.92: the list glides to the chosen row too (it jumped)
            const it = listV.itemAtIndex(ln.cur)
            if (!it) { listV.positionViewAtIndex(ln.cur, ListView.Contain); return }
            const base = listA.running ? listA.to : listV.contentY
            if (it.y < base + 4) ln.glide(listV, listA, ln.cur === 0 ? 0 : it.y - 8)
            else if (it.y + it.height > base + listV.height - 4) ln.glide(listV, listA, it.y + it.height - listV.height + 8)
        }
    }
    function reset() { gridA.stop(); listA.stop(); gridV.contentY = 0; listV.contentY = 0 }

    // a round icon button
    component RoundBtn: Rectangle {
        id: rb
        property string sym: ""
        property string glyph: ""
        property string tip: ""
        property bool on: false
        property bool fill: false
        property bool spin: false
        property bool small: false
        signal picked()
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: small ? 32 : 44; height: width; radius: Look.sq ? 0 : (width / 2)
        color: on ? m3.pal.primary : (rbm.containsMouse ? m3.pal.cardHi : "transparent")
        Behavior on color { ColorAnimation { duration: m3.itemDuration(140) } }
        scale: rbm.pressed ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: m3.itemDuration(160); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } }
        MIcon { anchors.centerIn: parent; name: rb.sym; glyph: rb.glyph; size: rb.small ? 16 : 20; filled: rb.fill
            color: rb.on ? m3.pal.inkPrimary : (rb.small ? m3.pal.inkContainer : m3.pal.dim)
            rotation: rb.spin ? 90 : 0; Behavior on rotation { NumberAnimation { duration: m3.itemDuration(320); easing.type: (Look.liquid ? Easing.OutCubic : Easing.OutBack) } } }
        MouseArea { id: rbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rb.picked() }
    }
}
