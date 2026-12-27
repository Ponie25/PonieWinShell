import QtQuick

// Settings > Bar layout: drag the modules of the DarkShadow bar between left, center and right,
// reorder them, group them into pills, or hide them.
Item {
    id: page
    readonly property var ctl: Window.window

    readonly property var info: ({
        "launcher": ["\udb80\udc3b", "Launcher"], "workspaces": ["\udb80\uddd8", "Workspaces"], "title": ["\udb81\uddb2", "Window title"],
        "media": ["\udb81\udf5a", "Music"], "tray": ["\udb81\udd70", "Tray"],
        "volume": ["\udb81\udd7e", "Volume"], "network": ["\udb81\udda9", "Wi-Fi"], "bluetooth": ["\udb80\udcaf", "Bluetooth"],
        "battery": ["\udb80\udc79", "Battery"], "notifications": ["\udb80\udc9a", "Notifications"], "power": ["\udb81\udc25", "Power"],
        "island": ["\udb80\udd50", "Island (clock)"], "visualizer": ["\udb81\udc7d", "Visualizer"],
        "weather": ["\udb81\udd99", "Weather"], "sysmon": ["\udb80\udd28", "System (CPU, RAM, disk)"], "music": ["\udb81\udf5a", "Music (player card)"], "focus": ["\udb84\udfab", "Focus (work and break timer)"]
    })
    readonly property var regions: ["left", "center", "right"]
    readonly property var defaults: ({
        left: ["launcher", "workspaces", "title"], center: ["island"],
        right: ["music", "tray", "volume", "bluetooth", "network", "battery", "notifications", "power"]
    })
    readonly property bool vertical: qb.position === "left" || qb.position === "right"

    ProfileSection { id: cfg; name: "bar" }
    readonly property var qb: cfg.data
    readonly property var lay: Object.assign({ groups: {} }, qb.layout)
    function saveLayout(next, status) {
        if (cfg.set("layout", next)) ctl.status = status || I18n.t("Applied")
    }

    function replaceLayout(layout, status) {
        const next = { left: layout.left.slice(), center: layout.center.slice(), right: layout.right.slice(), groups: {} }
        const used = next.left.concat(next.center, next.right)
        next.available = Object.keys(info).filter(module => !used.includes(module))
        saveLayout(next, status)
    }

    function groupsFor(zone) {
        if (Array.isArray(lay.groups[zone])) return lay.groups[zone]
        const modules = lay[zone]
        return qb.style === "pills" ? modules.map(module => [module]) : modules.length ? [modules] : []
    }

    // ready-made layouts (the island in the middle is the clock and everything that happens)
    readonly property var presets: [
        { k: "island", n: "Island", d: "Launcher and workspaces, the island, your status",
          l: { left: ["launcher", "workspaces"], center: ["island"], right: ["tray", "volume", "network", "battery", "notifications", "power"] } },
        { k: "focus", n: "Focus", d: "The window you work in, the island, a few icons",
          l: { left: ["workspaces", "title"], center: ["island"], right: ["volume", "network", "battery", "power"] } },
        { k: "full", n: "Everything", d: "All modules, music on the left",
          l: { left: ["launcher", "workspaces", "media"], center: ["island"], right: ["tray", "bluetooth", "network", "volume", "battery", "notifications", "power"] } },
        { k: "minimal", n: "Minimal", d: "Workspaces, the island, volume and power",
          l: { left: ["workspaces"], center: ["island"], right: ["volume", "power"] } },
        { k: "center", n: "All in the middle", d: "One group in the middle: great with the Notch style",
          l: { left: [], center: ["workspaces", "island", "volume", "network", "battery"], right: [] } }
    ]
    function same(a, b) { return JSON.stringify(a || []) === JSON.stringify(b || []) }
    function isPreset(l) {
        return Object.keys(lay.groups).length === 0 && regions.every(zone => same(lay[zone], l[zone]))
    }
    function usePreset(pr) { replaceLayout(pr.l, I18n.t("Bar layout: ") + I18n.t(pr.n)) }

    function chip(n) {
        const i = info[n] || ["•", n]
        return { name: n, icon: i[0], label: I18n.t(i[1]) }
    }
    // Settings has its own QML engine. DockWindows is null outside the shell.
    readonly property bool hasTray: !!DockWindows && typeof DockWindows.refreshTray === "function"
    function supported(name) { return name !== "tray" || hasTray }
    function chips(list) { return list.filter(supported).map(chip) }
    function visibleGroups(zone) {
        if ((M3.mac || vertical) && (qb.style === "islands" || qb.style === "pills")) {
            const modules = lay[zone].filter(supported)
            return qb.style === "pills" ? modules.map(module => [module]) : modules.length ? [modules] : []
        }
        return groupsFor(zone).map(group => group.filter(supported)).filter(group => group.length)
    }

    // ---------------- drag and drop ----------------
    property string dragName: ""
    property string dragKind: ""
    property string dragFrom: ""
    property string overZone: ""
    property int overIndex: -1
    property string overJoin: ""
    property real gx: 0
    property real gy: 0
    property real offX: 0
    property real offY: 0
    readonly property alias dragIcon: ghost.icon
    readonly property var zonesMod: [zLeft, zCenter, zRight, zHidden]

    function startDrag(c, x, y, ox, oy) {
        dragName = c.name; dragKind = c.kind; dragFrom = c.zone
        ghost.icon = c.icon; ghost.label = c.label
        offX = ox; offY = oy
        moveDrag(x, y)
    }
    function moveDrag(x, y, scroll) {
        gx = x; gy = y
        // near the top or the bottom of the page while dragging: the page scrolls, so a module can go from
        // "Not on the bar" up to the bar (and back) on a small window too
        if (scroll !== false && dragName !== "" && scroller.contentHeight > scroller.height) {
            if (y < 70) scroller.contentY = Math.max(0, scroller.contentY - 24)
            else if (y > height - 70) scroller.contentY = Math.min(scroller.contentHeight - scroller.height, scroller.contentY + 24)
        }
        const zs = zonesMod
        let hit = null
        for (let i = 0; i < zs.length; i++) {
            const p = zs[i].mapFromItem(page, x, y)
            if (p.x >= 0 && p.y >= 0 && p.x <= zs[i].width && p.y <= zs[i].height) { hit = zs[i]; break }
        }
        if (hit) {
            const p = hit.mapFromItem(page, x, y)
            if (scroll !== false) hit.scrollForDrag(p.x)
            const target = hit.dropTarget(p.x, p.y, dragName)
            overZone = hit.zone
            overIndex = target.index
            overJoin = target.join
        } else { overZone = ""; overIndex = -1; overJoin = "" }
    }
    function cancelDrag() { dragName = ""; dragKind = ""; overZone = ""; overIndex = -1; overJoin = "" }
    function endDrag(x, y) {
        moveDrag(x, y, false)
        const name = dragName, from = dragFrom, to = overZone, at = overIndex, join = overJoin
        cancelDrag()
        if (to === "" || !lay[from].includes(name)) return

        const next = JSON.parse(JSON.stringify(lay))
        const before = next[to].filter(supported).slice(at).find(module => module !== name)
        if (to !== "available" && !next.groups[to]) next.groups[to] = groupsFor(to).map(group => group.slice())
        next[from] = next[from].filter(module => module !== name)
        if (next.groups[from]) {
            next.groups[from] = next.groups[from].map(group => group.filter(module => module !== name))
                .filter(group => group.length)
        }
        const index = before ? next[to].indexOf(before) : next[to].length
        next[to].splice(index, 0, name)
        if (to !== "available") {
            const groups = next.groups[to]
            const match = groups.find(group => group.includes(join))
            if (match) {
                const at = match.indexOf(before)
                match.splice(at < 0 ? match.length : at, 0, name)
            } else {
                const groupIndex = groups.findIndex(group => group.includes(before))
                if (groupIndex < 0) groups.push([name])
                else {
                    const group = groups[groupIndex]
                    const at = group.indexOf(before)
                    if (at === 0) groups.splice(groupIndex, 0, [name])
                    else groups.splice(groupIndex + 1, 0, [name], group.splice(at))
                }
            }
            if (from === to && same(next[to], lay[to]) && same(groups, groupsFor(to))) return
        } else if (from === to && same(next[to], lay[to])) return
        saveLayout(next, to === "available" ? chip(name).label + I18n.t(" hidden") : chip(name).label + I18n.t(" moved"))
    }

    // V5.01: the page scrolls (Not on the bar sat below the window: only a bigger window showed it), and it stands
    // still while a module is dragged
    Flickable {
        id: scroller
        anchors.fill: parent
        anchors.bottomMargin: 6
        contentWidth: width
        contentHeight: col.implicitHeight + 30
        clip: true
        interactive: page.dragName === ""
        boundsBehavior: Flickable.StopAtBounds
        Behavior on contentY {
            enabled: !scroller.dragging && !scroller.flicking && !scrollWheel.active
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }
        WheelScroll { id: scrollWheel; flick: scroller }
    Column {
        id: col
        x: 24
        width: scroller.width - 48
        spacing: 10

        SectionTitle {
            text: I18n.t("Layouts")
            sub: I18n.t("Pick one to start from, then change it below. The island in the middle is your clock, and it grows into music, volume, notifications and today.")
        }
        Flow {
            width: parent.width
            spacing: 10
            Repeater {
                model: page.presets
                delegate: Rectangle {
                    id: pc
                    readonly property bool on: page.isPreset(modelData.l)
                    width: (parent.width - 20) / 3; height: 116
                    radius: M3.sq ? 0 : (on ? 28 : 18)
                    Behavior on radius { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                    color: on ? M3.primaryContainer : (pm.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                    Behavior on color { ColorAnimation { duration: 180 } }
                    scale: pm.pressed ? 0.97 : 1
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                    // a small bar: zones as tonal pills, the island in your key color
                    Item {
                        x: 14; y: 14; width: parent.width - 28; height: 26
                        Row {
                            id: lRow; spacing: 3; anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.l.left.length > 0
                            Repeater { model: modelData.l.left; delegate: Rectangle { width: 9; height: 9; radius: M3.sq ? 0 : (4.5); color: pc.on ? M3.inkPrimaryC : M3.inkDim; opacity: 0.8 } }
                        }
                        Row {
                            anchors.centerIn: parent; spacing: 3
                            Repeater { model: modelData.l.center
                                delegate: Rectangle { anchors.verticalCenter: parent.verticalCenter
                                    width: modelData === "island" ? 44 : 9; height: modelData === "island" ? 18 : 9; radius: M3.sq ? 0 : (height / 2)
                                    color: modelData === "island" ? M3.primary : (pc.on ? M3.inkPrimaryC : M3.inkDim); opacity: modelData === "island" ? 1 : 0.8 } }
                        }
                        Row {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                            Repeater { model: modelData.l.right; delegate: Rectangle { width: 9; height: 9; radius: M3.sq ? 0 : (4.5); color: pc.on ? M3.inkPrimaryC : M3.inkDim; opacity: 0.8 } }
                        }
                    }
                    Column {
                        x: 16; y: 52; width: parent.width - 32; spacing: 3
                        T { text: I18n.t(modelData.n); font.pixelSize: 14; font.bold: true; color: pc.on ? M3.inkPrimaryC : M3.ink }
                        T { kind: "reading"; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                            text: I18n.t(modelData.d); font.pixelSize: 11; color: pc.on ? M3.inkPrimaryC : M3.inkDim }
                    }
                    MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.usePreset(modelData) }
                }
            }
        }

        SectionTitle {
            text: I18n.t("Bar layout")
            sub: I18n.t("Drag a module close to another to share its pill. Drop it farther away for its own pill.")
        }

        Rectangle {
            width: parent.width
            height: 128
            radius: M3.sq ? 0 : M3.rL
            gradient: Gradient {
                GradientStop { position: 0; color: M3.stageTop }
                GradientStop { position: 1; color: M3.stageBottom }
            }

            Rectangle {
                id: barBg
                x: 10; y: 12
                width: parent.width - 20
                height: 74
                radius: M3.sq ? 0 : Math.round(14 * M3.shapeK)
                color: M3.alpha(M3.surface, page.ctl.flat || M3.minSolid ? 1 : Number(page.qb.opacity ?? 0.72))
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.07)

                Row {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 4
                    readonly property real leftNeed: Math.max(120, zLeft.idealWidth)
                    readonly property real rightNeed: Math.max(120, zRight.idealWidth)
                    readonly property real centerNeed: Math.max(72, Math.min(zCenter.idealWidth, width * 0.55))
                    readonly property real sideScale: Math.min(1, Math.max(0, width - centerNeed - 2 * spacing) / (leftNeed + rightNeed))

                    LayoutZone {
                        id: zLeft
                        zone: "left"; title: I18n.t(page.vertical ? "Top zone" : "Left zone"); page: page
                        compact: true; showPills: true
                        width: preview.leftNeed * preview.sideScale; height: parent.height
                        items: page.chips(page.lay.left); groups: page.visibleGroups(zone)
                    }
                    LayoutZone {
                        id: zCenter
                        zone: "center"; title: I18n.t("Center zone"); page: page
                        compact: true; showPills: true
                        align: Qt.AlignHCenter
                        width: parent.width - zLeft.width - zRight.width - 2 * preview.spacing; height: parent.height
                        items: page.chips(page.lay.center); groups: page.visibleGroups(zone)
                    }
                    LayoutZone {
                        id: zRight
                        zone: "right"; title: I18n.t(page.vertical ? "Bottom zone" : "Right zone"); page: page
                        compact: true; showPills: true
                        align: Qt.AlignRight
                        width: preview.rightNeed * preview.sideScale; height: parent.height
                        items: page.chips(page.lay.right); groups: page.visibleGroups(zone)
                    }
                }
            }

            Item {
                x: barBg.x + 4; y: barBg.y + barBg.height + 10
                width: barBg.width - 8; height: 16
                component Names: T {
                    property var list: []
                    text: list.filter(page.supported).map(module => page.chip(module).label).join("  ·  ")
                    font.pixelSize: 10
                    color: M3.inkDim
                    elide: Text.ElideRight
                }
                Names { list: page.lay.left; width: zLeft.width; leftPadding: 10 }
                Names { list: page.lay.center; x: zCenter.x; width: zCenter.width; horizontalAlignment: Text.AlignHCenter }
                Names { list: page.lay.right; x: zRight.x; width: zRight.width; horizontalAlignment: Text.AlignRight; rightPadding: 10 }
            }
        }

        SectionTitle { text: I18n.t("Not on the bar"); sub: I18n.t("Drag here to hide a module, or drag one back to the bar.") }
        LayoutZone {
            id: zHidden
            zone: "available"; page: page; wrap: true
            width: parent.width; height: Math.max(70, flow.implicitHeight + 34)
            color: hot ? Qt.rgba(1, 1, 1, 0.06) : M3.surfaceLow
            border.color: hot ? Qt.rgba(1, 1, 1, 0.35) : M3.outlineVariant
            items: page.chips(page.lay.available)
        }

        Flow {
            width: parent.width
            spacing: 10
            topPadding: 6
            Btn {
                text: I18n.t("Reset pill groups")
                icon: ""
                enabled: Object.keys(page.lay.groups).length > 0
                onClicked: page.saveLayout(Object.assign({}, page.lay, { groups: {} }))
            }
            Btn {
                text: I18n.t("Default layout")
                icon: ""
                onClicked: page.replaceLayout(page.defaults, I18n.t("Default layout"))
            }
        }


    }

    }

    // floating copy under the pointer while dragging
    Rectangle {
        id: ghost
        property string icon: ""
        property string label: ""
        visible: page.dragName !== "" && (page.overZone === "" || page.overZone === "available")
        x: page.gx - page.offX
        y: page.gy - page.offY
        z: 100
        height: 36
        width: grow.implicitWidth + 26
        radius: M3.sq ? 0 : Math.round(11 * M3.shapeK)
        color: M3.inverseSurface
        scale: 1.06
        Row {
            id: grow
            anchors.centerIn: parent
            spacing: 8
            T { kind: "icon"; text: ghost.icon; font.pixelSize: 14; color: M3.surface; anchors.verticalCenter: parent.verticalCenter }
            T { text: ghost.label; font.pixelSize: 12; font.bold: true; color: M3.surface; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
