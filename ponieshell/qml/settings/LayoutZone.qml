import QtQuick
import QtQuick.Controls as Controls

// A drop zone in the bar preview or the tray of hidden modules.
Rectangle {
    id: zr
    property string zone: ""
    property string title: ""
    property var items: []
    property var groups: []
    property var page
    property int align: Qt.AlignLeft
    property bool wrap: false
    property bool compact: false
    property bool showPills: false
    property url dragArtwork: ""
    readonly property real idealWidth: fl.implicitW + 24
    readonly property bool hot: !!page && page.dragKind === "mod" && page.overZone === zone
    readonly property int marker: hot ? page.overIndex : -1
    readonly property string joining: hot ? page.overJoin : ""
    readonly property alias flow: fl
    readonly property var ranges: {
        const result = []
        let start = 0
        for (const group of groups) {
            if (!group.length) continue
            result.push({ start: start, end: start + group.length - 1, modules: group })
            start += group.length
        }
        return result
    }
    readonly property var boundaries: ranges.slice(1).map(range => range.start)

    radius: M3.sq ? 0 : Math.round(12 * M3.shapeK)
    color: hot ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
    border.width: 1
    border.color: hot ? M3.outline : "transparent"
    Behavior on color { ColorAnimation { duration: M3.d(120) } }
    Behavior on border.color { ColorAnimation { duration: M3.d(120) } }

    T {
        visible: zr.title.length > 0
        x: 12; y: 4
        width: Math.max(0, zr.width - 24)
        horizontalAlignment: zr.align
        text: zr.title
        font.pixelSize: 10
        color: M3.inkDim
        elide: Text.ElideRight
    }

    function chipRect(index) {
        fl.ver
        const cell = rep.itemAt(index)
        if (!cell) return null
        return Qt.rect(fl.x + cell.x - viewport.contentX, fl.y + cell.y, cell.chip.width, cell.chip.height)
    }

    // In a narrow gap the nearer chip determines the pill. A wider gap or a drop above the chips creates a pill.
    function dropTarget(px, py, dragged) {
        let index = zr.items.length
        let join = ""
        let nearest = 8
        let insertNear = index
        for (let i = 0; i < items.length; i++) {
            if (items[i].name === dragged) continue
            const r = chipRect(i)
            if (!r) continue
            const cx = r.x + r.width / 2
            if (showPills) {
                if (px < cx) index = Math.min(index, i)
                const dx = Math.max(0, r.x - px, px - (r.x + r.width))
                const dy = Math.max(0, r.y - py, py - (r.y + r.height))
                const distance = Math.hypot(dx, dy)
                if (distance > nearest) continue
                nearest = distance
                join = items[i].name
                insertNear = px < cx ? i : i + 1
            } else if (py < r.y || (py <= r.y + r.height && px < cx)) {
                index = Math.min(index, i)
            }
        }
        return { index: join ? insertNear : index, join: join }
    }

    function markerPos(index, independent) {
        let previous = null
        let next = null
        for (let i = 0; i < items.length; i++) {
            if (items[i].name === page.dragName) continue
            const r = chipRect(i)
            if (!r) continue
            if (i < index) previous = r
            else { next = r; break }
        }
        if (!next && !previous) return Qt.point(fl.x + 12, fl.y)
        if (independent && next && previous) return Qt.point((previous.x + previous.width + next.x) / 2, next.y)
        return next ? Qt.point(next.x - 5, next.y) : Qt.point(previous.x + previous.width + 6, previous.y)
    }

    function scrollForDrag(x) {
        if (!showPills || viewport.contentWidth <= viewport.width) return
        if (x < 22) viewport.contentX = Math.max(0, viewport.contentX - 18)
        else if (x > width - 22) viewport.contentX = Math.min(viewport.contentWidth - viewport.width, viewport.contentX + 18)
    }

    Flickable {
        id: viewport
        anchors.fill: parent
        clip: zr.showPills && contentWidth > width
        contentWidth: zr.showPills ? Math.max(width, zr.idealWidth) : width
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        interactive: zr.showPills && contentWidth > width && zr.page.dragName === ""
        Controls.ScrollBar.horizontal: Controls.ScrollBar {
            policy: viewport.contentWidth > viewport.width ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
        }

        Repeater {
            model: zr.showPills ? zr.ranges : []
            delegate: Rectangle {
                required property var modelData
                readonly property var first: zr.chipRect(modelData.start)
                readonly property var last: zr.chipRect(modelData.end)
                readonly property bool target: modelData.modules.includes(zr.joining)
                readonly property point marker: target ? zr.markerPos(zr.marker, false) : Qt.point(0, 0)
                readonly property real previewStart: first ? (target ? Math.min(first.x - 4, marker.x - 12) : first.x - 4) : 0
                readonly property real previewEnd: last ? (target ? Math.max(last.x + last.width + 4, marker.x + 12) : last.x + last.width + 4) : 0
                visible: !!first && !!last
                x: previewStart + viewport.contentX
                y: fl.y - 3
                width: Math.max(0, previewEnd - previewStart)
                height: 42
                radius: M3.sq ? 0 : height / 2
                color: target ? M3.primaryContainer : M3.surfaceHigh
                border.width: target ? 2 : 1
                border.color: target ? M3.primary : M3.outlineVariant
            }
        }

        Flow {
            id: fl
            // Repeater.itemAt reflects the new delegates after itemAdded / itemRemoved.
            property int ver: 0
            readonly property real implicitW: {
                ver
                let w = 0
                for (let i = 0; i < rep.count; i++) { const it = rep.itemAt(i); if (it) w += it.width + spacing }
                return Math.max(0, w - spacing)
            }
            width: zr.wrap ? zr.width - 24 : implicitW + 1
            x: zr.wrap || zr.align === Qt.AlignLeft ? 12 : zr.align === Qt.AlignRight
                ? viewport.contentWidth - width - 12 : (viewport.contentWidth - width) / 2
            y: zr.wrap ? 16 : 23
            spacing: zr.showPills ? 12 : 6
            move: Transition { NumberAnimation { properties: "x,y"; duration: M3.d(180); easing.type: Easing.OutCubic } }
            Repeater {
                id: rep
                model: zr.items
                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property alias chip: moduleChip
                    width: moduleChip.width + (zr.showPills && zr.boundaries.includes(index + 1) ? 10 : 0)
                    height: moduleChip.height
                    onWidthChanged: fl.ver++

                    LayoutChip {
                        id: moduleChip
                        name: cell.modelData.name || ""
                        icon: cell.modelData.icon || ""
                        artwork: cell.modelData.artwork || ""
                        label: cell.modelData.label || ""
                        zone: zr.zone
                        page: zr.page
                        compact: zr.compact
                        dimmed: !!zr.page && zr.page.dragName === cell.modelData.name
                    }
                }
                onItemAdded: fl.ver++
                onItemRemoved: fl.ver++
            }
        }
    }

    T {
        visible: rep.count === 0 && !zr.hot
        x: 12; y: zr.showPills ? 30 : 24
        width: Math.max(0, zr.width - 24)
        horizontalAlignment: zr.align
        text: I18n.t("Drop here")
        font.pixelSize: 11
        color: M3.inkDim
        elide: Text.ElideRight
    }

    Rectangle {
        id: dropCue
        readonly property bool ownPill: zr.showPills && zr.joining === ""
        readonly property point mp: zr.marker >= 0 ? zr.markerPos(zr.marker, ownPill) : Qt.point(0, 0)
        visible: zr.marker >= 0 && mp.x >= 0 && mp.x <= zr.width
        x: Math.max(2, Math.min(zr.width - width - 2, mp.x - width / 2))
        y: mp.y + (zr.showPills ? 4 : 0)
        width: zr.showPills ? (ownPill ? 22 : 18) : 2
        height: zr.showPills ? 28 : 36
        radius: M3.sq ? 0 : width / 2
        color: ownPill ? M3.primaryContainer : M3.primary
        border.width: ownPill ? 2 : 0
        border.color: M3.primary
        T {
            visible: zr.showPills && zr.dragArtwork.toString() === ""
            anchors.centerIn: parent
            kind: "icon"
            text: zr.page.dragIcon
            color: dropCue.ownPill ? M3.inkPrimaryC : M3.inkPrimary
            font.pixelSize: 11
        }
        Image {
            visible: zr.showPills && zr.dragArtwork.toString() !== ""
            anchors.centerIn: parent
            width: 16; height: 16
            source: zr.dragArtwork
            fillMode: Image.PreserveAspectFit
        }
    }
}
