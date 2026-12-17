import QtQuick
import "../DockLayout.js" as DockLayout

Item {
    id: editor
    property var modules: []
    property var apps: []
    property var savedGroups: null
    property var iconForApp
    signal layoutChanged(var groups)

    implicitHeight: form.implicitHeight
    height: implicitHeight
    readonly property var defaults: DockLayout.defaults(modules, apps)
    readonly property var groups: DockLayout.resolve(defaults, savedGroups)
    readonly property string visibleSignature: JSON.stringify(DockLayout.visible(groups, defaults))
    readonly property var shownGroups: JSON.parse(visibleSignature)
    readonly property var appByKey: new Map(apps.map(app => ["app:" + DockLayout.appId(app), app]))
    readonly property var moduleInfo: ({
        pin: [0xF0403, "Pin"], launcher: [0xF003B, "All apps"], music: [0xF075A, "Music"],
        clock: [0xF0954, "Clock"], battery: [0xF0079, "Battery"], volume: [0xF057E, "Volume"],
        network: [0xF05A9, "Wi-Fi"], bluetooth: [0xF00AF, "Bluetooth"], weather: [0xF0595, "Weather"],
        sysmon: [0xF035B, "CPU & RAM"], search: [0xF0349, "App search"],
        notifications: [0xF009A, "Notifications"], control: [0xF062E, "Control center"], power: [0xF0425, "Session"]
    })

    function chip(key) {
        const app = appByKey.get(key)
        if (app) return { name: key, icon: "\uf013", label: app.entry ? app.entry.name : app.key,
            artwork: iconForApp ? iconForApp(app) : "" }
        const name = key.slice(4)
        const info = moduleInfo[name] || [0xF013, name]
        return { name: key, icon: String.fromCodePoint(info[0]), label: I18n.t(info[1]) }
    }

    property string dragName: ""
    readonly property string dragKind: "mod"
    property string overZone: ""
    property int overIndex: -1
    property string overJoin: ""
    property string dragIcon: ""
    property url dragArtwork: ""
    property point pointer
    property point offset

    function startDrag(chip, x, y, ox, oy) {
        dragIcon = chip.icon
        dragArtwork = chip.artwork
        offset = Qt.point(ox, oy)
        dragName = chip.name
        moveDrag(x, y)
    }

    function moveDrag(x, y, scroll) {
        pointer = Qt.point(x, y)
        const p = zone.mapFromItem(editor, x, y)
        const inside = p.x >= 0 && p.x <= zone.width && p.y >= 0 && p.y <= zone.height
        overZone = inside ? zone.zone : ""
        if (!inside) return
        if (scroll !== false) zone.scrollForDrag(p.x)
        const target = zone.dropTarget(p.x, p.y, dragName)
        overIndex = target.index
        overJoin = target.join
    }

    function cancelDrag() {
        dragName = ""
        overZone = ""
        overIndex = -1
        overJoin = ""
    }

    function endDrag(x, y) {
        moveDrag(x, y, false)
        const name = dragName
        const keys = DockLayout.flatten(shownGroups)
        const next = overZone && keys.includes(name)
            ? DockLayout.move(groups, name, keys.slice(overIndex).find(key => key !== name), overJoin) : null
        cancelDrag()
        if (next && JSON.stringify(next) !== JSON.stringify(groups)) layoutChanged(next)
    }

    Column {
        id: form
        width: parent.width
        spacing: 6
        T {
            width: parent.width
            text: I18n.t("Dock pill layout")
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        T {
            width: parent.width
            text: I18n.t("Drag close to another item to group them. Drop in open space to create a separate pill.")
            wrapMode: Text.WordWrap
            color: M3.inkDim
            font.pixelSize: 12
        }
        Rectangle {
            width: parent.width
            height: 86
            radius: M3.sq ? 0 : Math.round(14 * M3.shapeK)
            color: M3.surfaceLow
            border.color: M3.outlineVariant
            LayoutZone {
                id: zone
                objectName: "dockPillDropZone"
                anchors.fill: parent
                anchors.margins: 2
                zone: "dock"
                page: editor
                compact: true
                showPills: true
                items: DockLayout.flatten(editor.shownGroups).map(editor.chip)
                groups: editor.shownGroups
                dragArtwork: editor.dragArtwork
            }
        }
        Btn {
            visible: Array.isArray(editor.savedGroups)
            text: I18n.t("Reset pill layout")
            sym: "restart_alt"
            variant: "tonal"
            enabled: editor.dragName === ""
            onClicked: editor.layoutChanged(null)
        }

    }

    Rectangle {
        visible: editor.dragName !== "" && editor.overZone === ""
        x: editor.pointer.x - editor.offset.x
        y: editor.pointer.y - editor.offset.y
        z: 30
        width: 38; height: 36
        radius: M3.sq ? 0 : Math.round(11 * M3.shapeK)
        color: M3.primaryContainer
        border.color: M3.primary
        Image {
            visible: editor.dragArtwork.toString() !== ""
            anchors.centerIn: parent
            width: 22; height: 22
            source: editor.dragArtwork
            fillMode: Image.PreserveAspectFit
        }
        T {
            visible: editor.dragArtwork.toString() === ""
            anchors.centerIn: parent
            kind: "icon"
            text: editor.dragIcon
        }
    }
}
