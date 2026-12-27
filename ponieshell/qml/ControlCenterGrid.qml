import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import PonieShell.Backend 1.0
import "ControlCenterLayout.js" as Layout

Column {
    id: grid
    required property var colors
    required property var states
    required property Flickable scrollHost
    property var barTarget: null
    property bool motionEnabled: true
    property Component mediaComponent
    property bool active: false
    signal controlActivated(string key)
    signal controlDetails(string key)
    signal controlAdjusted(string key, real level)

    spacing: 10
    property var saved: Layout.defaults()
    readonly property var layout: Look.liquid && Layout.isStock(saved) ? Layout.glassDefaults(Look.golden) : saved
    property var draft: null
    property var original: null
    property var pendingLayout: null
    property var hiddenWhileEditing: []
    property var preview: null
    property string selected: ""
    property string status: ""
    property bool galleryOpen: false
    property var galleryItem: null
    property Item gallerySpace
    property point galleryPoint
    readonly property bool editing: draft !== null
    readonly property bool writing: pendingLayout !== null
    readonly property bool classicAudioRow: !Look.liquid && Layout.isDefault(preview || draft || saved)
        && rendered.some(item => item.key === "volume") && rendered.some(item => item.key === "mic")
    readonly property var selectedControl: Layout.controls[selected] || null
    readonly property var selectedItem: draft ? draft.find(item => item.key === selected) : null
    readonly property string unavailable: Object.keys(states).filter(key => states[key].available === false).join(" ")
    readonly property var visibleDraft: draft ? draft.filter(item => !hiddenWhileEditing.includes(item.key)) : []
    readonly property var rendered: editing
        ? (preview ? preview.filter(item => item.key === galleryItem?.key || !hiddenWhileEditing.includes(item.key)) : visibleDraft)
        : layout.filter(item => !unavailable.split(" ").includes(item.key))
    readonly property var geometry: Layout.pack(rendered, Look.liquid, Look.golden)
    readonly property var controlKeys: Object.keys(Layout.controls)
    readonly property var availableControls: editing ? Object.keys(Layout.controls).filter(key => states[key]?.available !== false && !draft.some(item => item.key === key)) : []

    readonly property string layoutText: ConfigBackend.controlLayout
    onLayoutTextChanged: if (!writing && !editing) saved = Layout.read(layoutText)
    Component.onCompleted: saved = Layout.read(layoutText)

    function startEditing() {
        if (writing || editing) return
        outputs?.close()
        tileOptions?.close()
        status = ""
        hiddenWhileEditing = unavailable.split(" ")
        original = layout
        draft = original
        editPointer.forceActiveFocus()
        Qt.callLater(() => { if (editing) scrollBy(0) })
    }
    function cancel() {
        editPointer.cancelGesture()
        tileOptions?.close()
        finishGalleryDrag(false)
        preview = null
        draft = null
        original = null
        hiddenWhileEditing = []
        selected = ""
        status = ""
        galleryOpen = false
    }
    function save() {
        if (!editing || writing) return
        const items = JSON.stringify(draft)
        // FileView does not emit saved when the requested contents are already present.
        if (items === JSON.stringify(original) || items === JSON.stringify(saved)) {
            cancel()
            return
        }
        tileOptions?.close()
        pendingLayout = draft
        if (ConfigBackend.saveControlLayout(JSON.stringify({version: 1, items: draft, knownKeys: controlKeys}))) {
            saved = pendingLayout
            pendingLayout = null
            cancel()
        } else {
            pendingLayout = null
            status = Tr.t("Could not save the Control Center layout")
        }
    }
    function reset() {
        editPointer.cancelGesture()
        finishGalleryDrag(false)
        tileOptions?.close()
        preview = null
        hiddenWhileEditing = unavailable.split(" ")
        draft = Look.liquid ? Layout.glassDefaults(Look.golden) : Layout.defaults()
        selected = ""
        status = ""
    }
    function add(key, size) {
        if (writing || !availableControls.includes(key)) return
        const control = Layout.controls[key]
        const added = { key, size: control.sizes.includes(size) ? size : control.size }
        hiddenWhileEditing = hiddenWhileEditing.filter(item => item !== key)
        draft = draft.concat(added)
        selected = key
        Qt.callLater(() => { if (selected === key) revealTile(key) })
    }
    function scrollBy(delta) {
        const view = scrollHost
        const old = view.contentY
        const next = Math.max(0, Math.min(view.contentHeight - view.height, old + delta))
        if (next !== old) view.contentY = next
        return view.contentY - old
    }
    function inViewport(point) {
        return point.x >= 0 && point.x <= scrollHost.width && point.y >= 0 && point.y <= scrollHost.height
    }
    function revealTile(key) {
        const tile = geometry.tiles.find(item => item.key === key)
        if (!tile) return
        const y = board.mapToItem(scrollHost, 0, tile.top).y
        if (y < 0) scrollBy(y - 6)
        else if (y + tile.height > scrollHost.height) scrollBy(y + tile.height - scrollHost.height + 6)
    }
    function selectAdjacent(dx, dy) {
        const tiles = geometry.tiles
        const current = tiles.find(item => item.key === selected)
        let next = null, best = Infinity
        for (const tile of tiles) {
            if (!current) {
                if (!next || tile.top < next.top || (tile.top === next.top && tile.x < next.x)) next = tile
                continue
            }
            const x = (tile.x + tile.w / 2) - (current.x + current.w / 2)
            const y = ((tile.top + tile.height / 2) - (current.top + current.height / 2)) / (Look.liquid ? Layout.step(Look.golden) : 78)
            const along = x * dx + y * dy
            const across = x * dy + y * dx
            if (along <= 0) continue
            const score = along * along + 3 * across * across
            if (score < best) { best = score; next = tile }
        }
        if (next) { selected = next.key; revealTile(selected) }
    }
    function startGalleryDrag(key, size, space) {
        if (writing || !galleryOpen || !availableControls.includes(key) || !Layout.controls[key].sizes.includes(size)) return
        tileOptions?.close()
        galleryItem = { key, size }
        gallerySpace = space
    }
    function moveGalleryDrag(point) {
        if (!galleryItem || !gallerySpace) return
        galleryPoint = point
        const p = scrollHost.mapFromItem(gallerySpace, point.x, point.y)
        if (!inViewport(p)) {
            preview = null
            return
        }
        const target = board.mapFromItem(gallerySpace, point.x, point.y)
        const shape = Layout.previewTile(galleryItem.key, galleryItem.size)
        const halfHeight = Look.golden ? (shape.h * Layout.step(true) - Layout.gap(true)) / 2
            : shape.h * (Look.liquid ? Layout.step(false) / 2 : 39)
        const arranged = Layout.placeNear(visibleDraft.concat(galleryItem), galleryItem.key,
            target.x / board.stepX - shape.w / 2, target.y - halfHeight, Look.liquid, Look.golden)
        preview = Layout.mergeVisible(draft, arranged, hiddenWhileEditing)
    }
    function finishGalleryDrag(drop) {
        if (galleryItem && preview && drop && galleryOpen && editing && !writing) {
            hiddenWhileEditing = hiddenWhileEditing.filter(key => key !== galleryItem.key)
            draft = preview
            selected = galleryItem.key
        }
        if (galleryItem) preview = null
        galleryItem = null
        gallerySpace = null
    }
    Timer {
        interval: 30; repeat: true
        running: !!grid.galleryItem && !!grid.preview
        onTriggered: {
            const view = grid.scrollHost
            const p = view.mapFromItem(grid.gallerySpace, grid.galleryPoint.x, grid.galleryPoint.y)
            const speed = p.y < 26 ? -8 : (p.y > view.height - 26 ? 8 : 0)
            if (grid.scrollBy(speed)) grid.moveGalleryDrag(grid.galleryPoint)
        }
    }
    function removeSelected() {
        draft = draft.filter(item => item.key !== selected)
        selected = ""
    }
    function toggleGallery() {
        tileOptions?.close()
        if (galleryOpen) finishGalleryDrag(false)
        galleryOpen = !galleryOpen
        if (!galleryOpen && editing) editPointer.forceActiveFocus()
    }
    function goBack() {
        if (outputs?.opened) outputs?.close()
        else if (tileOptions?.opened) tileOptions?.close()
        else if (editPointer.origin && editPointer.moved) editPointer.cancelGesture()
        else if (galleryOpen) toggleGallery()
        else if (editing) cancel()
        else return false
        return true
    }
    onActiveChanged: if (!active) { outputs?.close(); cancel() }

    readonly property var currentSink: AudioBackend.hasOutput ? {name: Tr.t("Default output")} : null
    readonly property var sinks: currentSink ? [currentSink] : []
    readonly property var outputs: outputsLoader.item
    property bool choosingMode: false
    readonly property var choices: choosingMode ? states.profile.modes : sinks
    function showOutputs(tile, power = false) {
        choosingMode = power
        outputsLoader.active = true
        const below = tile.mapToItem(scrollHost, 0, tile.height + 5)
        const above = tile.mapToItem(scrollHost, 0, -5)
        outputs.x = Math.max(0, Math.min(scrollHost.width - outputs.width, below.x))
        outputs.y = below.y + outputs.height <= scrollHost.height ? below.y : Math.max(0, above.y - outputs.height)
        outputs.open()
    }
    Loader {
        id: outputsLoader
        active: false
        function unload() { if (!item?.visible) active = false }
        sourceComponent: Controls.Popup {
            onClosed: Qt.callLater(outputsLoader.unload)
            parent: grid.scrollHost
            width: Math.min(parent.width, 290)
            height: Math.min(grid.scrollHost.height, Math.max(48, Math.min(2 * padding + grid.choices.length * 36, 224)))
            padding: 4
            focus: true
            closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
            background: Rectangle {
                radius: Look.sq ? 0 : 16
                color: grid.colors.card
                border.width: 1; border.color: grid.colors.track
            }
            contentItem: ListView {
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: grid.outputs?.visible ? grid.choices : []
                Controls.ScrollBar.vertical: Basic.ScrollBar {}
                delegate: Action {
                    required property var modelData
                    width: ListView.view.width; height: 36
                    text: grid.choosingMode ? modelData.label : modelData.nickname || modelData.description || modelData.name
                    symbol: grid.choosingMode ? (modelData.key === grid.states.profile.current ? "check" : modelData.icon) : modelData === grid.currentSink ? "check" : "speaker"
                    glyph: grid.choosingMode ? "" : modelData === grid.currentSink ? "󰄬" : "󰓃"
                    leftAligned: true
                    onClicked: {
                        if (grid.choosingMode) PowerBackend.setPowerMode(modelData.key)
                        else Qt.openUrlExternally("ms-settings:sound")
                        outputs?.close()
                    }
                }
                Text {
                    visible: grid.choices.length === 0
                    anchors.centerIn: parent
                    text: Tr.t("No audio output"); color: grid.colors.dim
                    font.family: Fonts.main; font.pixelSize: 12
                }
            }
        }
    }

    readonly property var barModules: {
        const bar = JSON.parse(ConfigBackend.barConfigJson).layout || {}
        return [].concat(bar.left || [], bar.center || [], bar.right || [])
    }
    function pinSelected() {
        const module = selectedControl?.bar
        if (!module || barModules.includes(module)) return
        status = Tr.t(ConfigBackend.pinControl(module) ? "Pinned to the bar" : "Could not pin to the bar")
    }

    component Action: Controls.AbstractButton {
        id: action
        property string symbol: ""
        property string glyph: ""
        property bool chosen: false
        property bool primary: false
        property bool leftAligned: false
        implicitWidth: actionLabel.implicitWidth + (actionIcon.visible ? actionIcon.implicitWidth + actionRow.spacing : 0) + 24
        implicitHeight: 32
        hoverEnabled: true
        padding: 0
        Accessible.name: text
        background: Rectangle {
            radius: Look.sq ? 0 : 11
            color: action.primary || action.chosen ? grid.colors.primary : (action.hovered || action.visualFocus ? grid.colors.track : "transparent")
            opacity: action.enabled ? 1 : 0.4
        }
        contentItem: Item {
            Row {
                id: actionRow
                x: action.leftAligned ? 9 : (parent.width - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                readonly property color ink: action.primary || action.chosen ? grid.colors.inkPrimary : grid.colors.fg
                MIcon {
                    id: actionIcon
                    visible: action.symbol !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: action.symbol; glyph: action.glyph; size: 15; color: actionRow.ink
                }
                Text {
                    id: actionLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, action.width - 24 - (actionIcon.visible ? actionIcon.width + actionRow.spacing : 0)))
                    elide: Text.ElideRight
                    text: action.text; color: actionRow.ink
                    font.family: Fonts.main; font.pixelSize: 12; font.weight: Font.Medium
                    opacity: action.enabled ? 1 : 0.55
                }
            }
        }
    }
    component EditorText: Text {
        color: grid.colors.dim
        font.family: Fonts.main
        font.pixelSize: 12
        wrapMode: Text.WordWrap
    }

    property Component finishButton: Component {
        Action {
            text: Tr.t("Done")
            primary: true
            enabled: !grid.writing
            onClicked: grid.save()
        }
    }
    property Component footer: Component {
        Item {
            Rectangle { width: parent.width; height: 1; color: grid.colors.track }
            EditorText {
                visible: grid.editing && text !== ""
                x: 4; y: 4; width: parent.width - 8
                maximumLineCount: 1; elide: Text.ElideRight
                text: grid.status
            }
            Action {
                anchors.right: parent.right; anchors.bottom: parent.bottom
                visible: !grid.editing
                text: Tr.t("Edit layout"); symbol: "edit"; glyph: "󰏫"
                onClicked: grid.startEditing()
            }
            Action {
                width: Math.min(implicitWidth, Math.max(0, parent.width - resetAction.width - 8))
                anchors.left: parent.left; anchors.bottom: parent.bottom
                visible: grid.editing
                enabled: !grid.writing
                text: Tr.t("Add controls")
                symbol: "add"; glyph: "+"; chosen: grid.galleryOpen
                onClicked: grid.toggleGallery()
            }
            Action {
                id: resetAction
                anchors.right: parent.right; anchors.bottom: parent.bottom
                visible: grid.editing
                text: Tr.t("Reset")
                enabled: !grid.writing
                onClicked: grid.reset()
            }
        }
    }

    readonly property var tileOptions: tileOptionsLoader.item
    function showTileOptions(x, y) {
        tileOptionsLoader.active = true
        const p = board.mapToItem(scrollHost, x, y)
        tileOptions.x = Math.max(0, Math.min(scrollHost.width - tileOptions.width, p.x))
        tileOptions.y = Math.max(0, Math.min(scrollHost.height - tileOptions.height, p.y))
        tileOptions.open()
    }
    Loader {
        id: tileOptionsLoader
        active: false
        function unload() { if (!item?.visible) active = false }
        sourceComponent: Controls.Popup {
            onClosed: Qt.callLater(tileOptionsLoader.unload)
            parent: grid.scrollHost
            width: Math.min(parent.width, 278)
            padding: 8
            focus: true
            closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
            background: Rectangle {
                radius: Look.sq ? 0 : 15
                color: grid.colors.card
                border.width: 1; border.color: grid.colors.track
            }
            contentItem: Column {
                spacing: 3
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 2
                    Repeater {
                        model: grid.selectedControl?.sizes || []
                        delegate: Action {
                            required property string modelData
                            width: 48; height: 28
                            text: modelData.replace("x", " × ")
                            chosen: grid.selectedItem?.size === modelData
                            enabled: !grid.writing
                            onClicked: {
                                grid.draft = Layout.resize(grid.draft, grid.selected, modelData)
                                tileOptions?.close()
                            }
                        }
                    }
                }
                Rectangle { width: parent.width; height: 1; color: grid.colors.track }
                Action {
                    width: parent.width; height: 30
                    leftAligned: true
                    text: Tr.t("Remove"); symbol: "remove_circle_outline"; glyph: "−"
                    enabled: !grid.writing
                    onClicked: { tileOptions?.close(); grid.removeSelected() }
                }
                Action {
                    width: parent.width; height: 30
                    leftAligned: true
                    symbol: "push_pin"; glyph: "󰐃"
                    visible: !!grid.selectedControl?.bar
                    readonly property bool pinned: grid.barModules.includes(grid.selectedControl?.bar)
                    enabled: !grid.writing && !pinned
                    text: Tr.t(pinned ? "Pinned to the bar" : "Pin to bar")
                    onClicked: { grid.pinSelected(); tileOptions?.close() }
                }
            }
        }
    }

    Item {
        id: board
        readonly property real gap: Look.liquid ? Layout.gap(Look.golden) : 8
        readonly property real cellWidth: Math.max(0, (width - (Layout.columns - 1) * gap) / Layout.columns)
        readonly property real stepX: cellWidth + gap
        width: parent.width
        height: Math.max(grid.geometry.height, grid.editing ? 68 : 0)
        visible: height > 0
        function tileX(placement) {
            return grid.classicAudioRow && placement.key === "mic" ? (width - gap) * 0.62 + gap : placement.x * stepX
        }
        function delegateFor(key) { return tileRepeater.itemAt(grid.controlKeys.indexOf(key)) }
        function tileWidth(placement) {
            if (grid.classicAudioRow && placement.key === "volume") return (width - gap) * 0.62
            if (grid.classicAudioRow && placement.key === "mic") return (width - gap) * 0.38
            return placement.w * stepX - gap
        }
        Rectangle {
            anchors.fill: parent
            visible: grid.editing && grid.geometry.tiles.length === 0
            radius: Look.sq ? 0 : 18
            color: grid.colors.line
            MIcon { anchors.centerIn: parent; name: "add"; glyph: "+"; color: grid.colors.dim; size: 22 }
        }
        Repeater {
            id: tileRepeater
            model: grid.controlKeys
            delegate: ControlCenterTile {
                id: tile
                required property string modelData
                readonly property var position: grid.geometry.tiles.find(entry => entry.key === modelData)
                placement: position || { key: modelData, w: 1, h: 1, x: 0, top: 0, height: 0 }
                property bool settled: false
                function armMotion() { if (visible) settled = true }
                onVisibleChanged: {
                    if (visible) Qt.callLater(armMotion)
                    else settled = false
                }
                Component.onCompleted: Qt.callLater(armMotion)
                visible: !!position
                control: Layout.controls[placement.key]
                state: grid.states[placement.key] || {}
                colors: grid.colors
                x: board.tileX(placement); y: placement.top
                width: board.tileWidth(placement)
                dropPreview: grid.galleryItem?.key === placement.key ||
                    (editPointer.overBar && editPointer.canPin && grid.selected === placement.key)
                opacity: dropPreview ? 0.66 : 1
                height: placement.height
                selected: grid.selected === placement.key
                editing: grid.editing
                mediaComponent: grid.mediaComponent
                Behavior on x { enabled: tile.settled && grid.editing && grid.motionEnabled && !Look.lite; NumberAnimation { duration: Look.motionDuration(130); easing.type: Easing.OutCubic } }
                Behavior on y { enabled: tile.settled && grid.editing && grid.motionEnabled && !Look.lite; NumberAnimation { duration: Look.motionDuration(130); easing.type: Easing.OutCubic } }
                Behavior on width { enabled: tile.settled && grid.editing && grid.motionEnabled && !Look.lite; NumberAnimation { duration: Look.motionDuration(130); easing.type: Easing.OutCubic } }
                Behavior on height { enabled: tile.settled && grid.editing && grid.motionEnabled && !Look.lite; NumberAnimation { duration: Look.motionDuration(130); easing.type: Easing.OutCubic } }
                onActivated: placement.key === "profile" ? grid.showOutputs(tile, true) : control.kind === "output" ? grid.showOutputs(tile) : grid.controlActivated(placement.key)
                onDetails: placement.key === "volume" || placement.key === "media"
                    ? grid.showOutputs(tile) : grid.controlDetails(placement.key)
                onLevelChanged: level => grid.controlAdjusted(placement.key, level)
            }
        }
        MouseArea {
            id: editPointer
            anchors.fill: parent
            enabled: grid.editing && !grid.writing
            visible: enabled
            activeFocusOnTab: true
            Accessible.role: Accessible.Pane
            Accessible.name: Tr.t("Editing layout")
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property bool menuPressed: false
            property var origin: null
            property point start
            property point pointer
            property bool resizing: false
            property bool moved: false
            property bool overBar: false
            readonly property bool canPin: !!grid.selectedControl?.bar &&
                !grid.barModules.includes(grid.selectedControl.bar)
            cursorShape: overBar ? (canPin ? Qt.DragCopyCursor : Qt.ForbiddenCursor)
                : (pressed ? resizing : overCorner(mouseX, mouseY)) ? Qt.SizeFDiagCursor
                : pressed && origin && !menuPressed ? Qt.ClosedHandCursor
                : overRemove(mouseX, mouseY) ? Qt.PointingHandCursor
                : hit(mouseX, mouseY) ? Qt.OpenHandCursor : Qt.ArrowCursor
            function hit(x, y) {
                return grid.geometry.tiles.find(placement => {
                    const item = board.delegateFor(placement.key)
                    return item && item.visible && x >= item.x && x < item.x + item.width && y >= item.y && y < item.y + item.height
                })
            }
            function onHandle(item, rect, x, y) {
                const localX = x - item.x, localY = y - item.y
                return localX >= rect.x && localX < rect.x + rect.width && localY >= rect.y && localY < rect.y + rect.height
            }
            function overRemove(x, y) {
                if (!Look.liquid) return false
                const tile = hit(x, y)
                if (!tile) return false
                const item = board.delegateFor(tile.key)
                return onHandle(item, item.removeRect, x, y)
            }
            function overCorner(x, y) {
                const item = board.delegateFor(grid.selected)
                return !!item && item.visible && item.control.sizes.length > 1 && onHandle(item, item.resizeRect, x, y)
            }
            function cancelGesture() {
                overBar = false
                if (origin) grid.preview = null
                origin = null
                moved = false
            }
            function updatePreview() {
                if (!origin || menuPressed) return
                const dx = pointer.x - start.x, dy = pointer.y - start.y
                if (!moved && Math.abs(dx) + Math.abs(dy) < 8) return
                moved = true
                // Qt keeps the mouse grab outside this window. Test the actual
                // bar HWND in global logical coordinates, including side bars.
                overBar = !resizing && !!grid.barTarget?.acceptsControl(mapToGlobal(pointer.x, pointer.y))
                if (overBar) {
                    grid.preview = null
                    return
                }
                if (resizing) {
                    const size = Layout.snapSize(origin, dx / board.stepX, dy / (Look.liquid ? Layout.step(Look.golden) : 78))
                    grid.preview = Layout.resize(grid.draft, origin.key, size)
                } else {
                    const inView = grid.inViewport(mapToItem(grid.scrollHost, pointer.x, pointer.y))
                    if (inView) {
                        const arranged = Layout.placeNear(grid.visibleDraft, origin.key, origin.x + dx / board.stepX, origin.top + dy, Look.liquid, Look.golden)
                        grid.preview = Layout.mergeVisible(grid.draft, arranged, grid.hiddenWhileEditing)
                    } else grid.preview = null
                }
            }
            onPressed: mouse => {
                origin = hit(mouse.x, mouse.y) || null
                menuPressed = !!origin && (mouse.button === Qt.RightButton || (mouse.modifiers & Qt.ControlModifier) !== 0)
                resizing = !!origin && !menuPressed && overCorner(mouse.x, mouse.y)
                forceActiveFocus()
                start = Qt.point(mouse.x, mouse.y)
                pointer = start
                moved = false
                grid.selected = origin ? origin.key : ""
                grid.status = ""
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                pointer = Qt.point(mouse.x, mouse.y)
                updatePreview()
            }
            onReleased: mouse => {
                if (origin && moved) {
                    pointer = Qt.point(mouse.x, mouse.y)
                    updatePreview()
                    if (overBar) {
                        if (canPin) grid.pinSelected()
                        else if (grid.selectedControl?.bar) grid.status = Tr.t("Pinned to the bar")
                    } else if (grid.preview) grid.draft = grid.preview
                } else if (origin && (menuPressed || resizing)) grid.showTileOptions(mouse.x, mouse.y)
                else if (origin && overRemove(start.x, start.y) && overRemove(mouse.x, mouse.y)
                        && hit(mouse.x, mouse.y)?.key === origin.key) grid.removeSelected()
                else if (!origin && !grid.galleryOpen && grid.geometry.tiles.length === 0) grid.toggleGallery()
                cancelGesture()
            }
            onCanceled: cancelGesture()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Left) grid.selectAdjacent(-1, 0)
                else if (event.key === Qt.Key_Right) grid.selectAdjacent(1, 0)
                else if (event.key === Qt.Key_Up) grid.selectAdjacent(0, -1)
                else if (event.key === Qt.Key_Down) grid.selectAdjacent(0, 1)
                else if (grid.selectedItem && event.key === Qt.Key_Delete) grid.removeSelected()
                else if (grid.selectedItem && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Menu].includes(event.key)) {
                    const tile = grid.geometry.tiles.find(item => item.key === grid.selected)
                    if (tile) grid.showTileOptions(board.tileX(tile) + 12, tile.top + 18)
                } else return
                event.accepted = true
            }
            Timer {
                running: editPointer.pressed && editPointer.moved && !editPointer.resizing
                interval: 30; repeat: true
                onTriggered: {
                    const view = grid.scrollHost
                    const p = editPointer.mapToItem(view, editPointer.pointer.x, editPointer.pointer.y)
                    if (!grid.inViewport(p)) return
                    const speed = p.y < 24 ? -7 : (p.y > view.height - 24 ? 7 : 0)
                    const delta = grid.scrollBy(speed)
                    if (!delta) return
                    editPointer.pointer = Qt.point(editPointer.pointer.x, editPointer.pointer.y + delta)
                    editPointer.updatePreview()
                }
            }
        }
    }

}
