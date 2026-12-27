import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import "ControlCenterLayout.js" as Layout

Rectangle {
    id: gallery
    required property var colors
    required property var available
    required property var states
    required property Item dragSurface
    property bool canDrag: true
    property real maximumHeight: 640
    signal dismissed()
    signal addRequested(string key, string size)
    signal dragStarted(string key, string size)
    signal dragPosition(point position)
    signal dragFinished(bool drop)

    readonly property var sections: ["All", "Connections", "Audio", "System"]
    property string section: "All"
    property string current: ""
    property var entryOrder: []
    property var previewSizes: ({})
    property string dragKey: ""
    property bool dragCancelled: false
    property var dragShape: null
    property point pointer
    readonly property var entries: {
        const query = search.text.trim().toLocaleLowerCase()
        return entryOrder.filter(key => {
            const info = Layout.controls[key]
            const group = info.group || "System"
            return (section === "All" || group === section)
                && (!query || [Tr.t(info.label), info.label].some(label => label.toLocaleLowerCase().includes(query)))
        })
    }
    readonly property string selection: entries.includes(current) ? current
        : (entries.length && available.includes(entries[0]) ? entries[0] : "")
    function sizeFor(key) { return previewSizes[key] || Layout.controls[key].size }
    function changeSize(key, size) { previewSizes = Object.assign({}, previewSizes, { [key]: size }) }
    function clearDrag(drop) {
        if (!dragKey) return
        dragCancelled = !drop
        dragKey = ""
        dragFinished(drop)
    }
    // A Loader can construct the gallery already visible.
    Component.onCompleted: if (visible && !entryOrder.length) openLibrary()
    function openLibrary() {
        entryOrder = available.concat(Object.keys(Layout.controls).filter(key => !available.includes(key)))
        browse.contentY = 0
        search.forceActiveFocus()
    }
    onVisibleChanged: {
        if (!visible) {
            clearDrag(false)
            search.text = ""
            section = "All"
            current = ""
            previewSizes = ({})
        } else openLibrary()
    }

    height: Math.min(maximumHeight, Math.max(390, cards.implicitHeight + 176))
    radius: Look.sq ? 0 : 28
    color: colors.surface
    border.width: Look.golden && galleryGlass.painted ? 0 : 1; border.color: colors.line
    clip: true
    ShellGlass {
        id: galleryGlass
        materialRole: "menu"
        dark: !gallery.colors.light
                lensColor: gallery.colors.lensColor ?? null
        opacity: Look.golden ? gallery.colors.a : Look.glassOpacity
    }
    Frame {}
    MouseArea { anchors.fill: parent }

    component LibraryButton: Controls.AbstractButton {
        id: action
        property string symbol: ""
        property string glyph: ""
        property bool chosen: false
        implicitHeight: 28
        implicitWidth: symbol ? implicitHeight : caption.implicitWidth + 16
        padding: 0
        hoverEnabled: true
        Accessible.name: text
        background: Rectangle {
            radius: Look.sq ? 0 : 10
            color: action.chosen ? gallery.colors.primary : (action.hovered || action.visualFocus ? gallery.colors.cardHi : gallery.colors.card)
            opacity: action.enabled ? 1 : 0.72
        }
        contentItem: Item {
            Text {
                id: caption
                anchors.centerIn: parent
                visible: !action.symbol
                text: action.text
                font.family: Fonts.main; font.pixelSize: 11; font.weight: Font.Medium
                color: action.chosen ? gallery.colors.inkPrimary : gallery.colors.fg
            }
            MIcon {
                anchors.centerIn: parent
                visible: !!action.symbol
                name: action.symbol; glyph: action.glyph; size: 15
                color: action.chosen ? gallery.colors.inkPrimary : gallery.colors.fg
            }
        }
    }

    Item {
        id: header
        x: 14; y: 12; width: parent.width - 28; height: 32
        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: Tr.t("Add controls"); color: gallery.colors.fg
            font.family: Fonts.main; font.pixelSize: 15; font.weight: Font.DemiBold
        }
        LibraryButton {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: Tr.t("Close"); symbol: "close"; glyph: ""
            onClicked: gallery.dismissed()
        }
    }
    Basic.TextField {
        id: search
        x: 14; y: header.y + header.height + 9; width: parent.width - 28; height: 34
        leftPadding: 34; rightPadding: 10
        placeholderText: Tr.t("Search controls"); placeholderTextColor: gallery.colors.dim
        color: gallery.colors.fg; selectionColor: gallery.colors.primary; selectedTextColor: gallery.colors.inkPrimary
        font.family: Fonts.main; font.pixelSize: 12
        Accessible.name: placeholderText
        background: Rectangle {
            radius: Look.sq ? 0 : 11; color: gallery.colors.card
            border.width: search.activeFocus ? 1 : 0; border.color: gallery.colors.primary
        }
        MIcon { x: 11; anchors.verticalCenter: parent.verticalCenter; size: 16; name: "search"; glyph: ""; color: gallery.colors.dim }
        onTextChanged: browse.contentY = 0
    }
    Flickable {
        id: filters
        x: 14; y: search.y + search.height + 9; width: parent.width - 28; height: 28
        contentWidth: categories.width; flickableDirection: Flickable.HorizontalFlick
        clip: true; boundsBehavior: Flickable.StopAtBounds
        Row {
            id: categories
            spacing: 5
            Repeater {
                model: gallery.sections
                LibraryButton {
                    required property string modelData
                    text: Tr.t(modelData); chosen: gallery.section === modelData
                    onClicked: {
                        gallery.section = modelData
                        browse.contentY = 0
                    }
                }
            }
        }
    }
    Flickable {
        id: browse
        x: 14; y: filters.y + filters.height + 12
        width: parent.width - 28; height: Math.max(0, sizes.y - y - 8)
        contentHeight: cards.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Controls.ScrollBar.vertical: Basic.ScrollBar {}
        Text {
            visible: gallery.entries.length === 0
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            y: 20; text: Tr.t("No controls found"); color: gallery.colors.dim
            font.family: Fonts.main; font.pixelSize: 12
        }
        Grid {
            id: cards
            width: browse.width - 4
            columns: 2; columnSpacing: 9; rowSpacing: 9
            Repeater {
                model: gallery.entries
                Rectangle {
                    id: card
                    required property string modelData
                    readonly property var control: Layout.controls[modelData]
                    readonly property bool canAdd: gallery.available.includes(modelData)
                    readonly property var shape: Layout.previewTile(modelData, gallery.sizeFor(modelData))
                    width: (cards.width - cards.columnSpacing) / 2; height: 117
                    radius: Look.sq ? 0 : 15
                    color: gallery.colors.line
                    border.width: 1
                    border.color: gallery.selection === modelData ? gallery.colors.primary : gallery.colors.track
                    ControlCenterTile {
                        width: Look.liquid ? card.shape.w * Layout.glassStep - Layout.glassGap : card.shape.w * 86 + (card.shape.w - 1) * 8
                        height: Layout.compactAudio(card.shape, Look.golden) ? Layout.audioHeight
                            : Look.liquid ? card.shape.h * Layout.glassStep - Layout.glassGap : card.shape.h === 2 ? 134 : 64
                        scale: Math.min(0.65, (parent.width - 28) / width, 71 / height)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (83 - height) / 2
                        placement: card.shape
                        control: card.control
                        state: gallery.states[card.modelData] || {}
                        colors: gallery.colors
                        sample: true
                        enabled: false
                        opacity: card.canAdd ? 1 : 0.55
                    }
                    Text {
                        x: 7; y: 89; width: parent.width - 14
                        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: Tr.t(card.control.label); color: card.canAdd ? gallery.colors.fg : gallery.colors.dim
                        font.family: Fonts.main; font.pixelSize: 11; font.weight: Font.Medium
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        activeFocusOnTab: card.canAdd
                        Accessible.role: Accessible.Button
                        Accessible.name: Tr.t(card.control.label)
                        onActiveFocusChanged: if (activeFocus) gallery.current = card.modelData
                        Keys.onPressed: event => {
                            if (!card.canAdd || ![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) return
                            gallery.addRequested(card.modelData, gallery.sizeFor(card.modelData))
                            event.accepted = true
                        }
                        preventStealing: card.canAdd && gallery.canDrag
                        cursorShape: gallery.dragKey ? Qt.ClosedHandCursor : (card.canAdd && gallery.canDrag ? Qt.OpenHandCursor : Qt.PointingHandCursor)
                        property point pressPoint
                        onPressed: mouse => {
                            gallery.dragCancelled = false
                            gallery.current = card.modelData
                            pressPoint = Qt.point(mouse.x, mouse.y)
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || gallery.dragCancelled || !card.canAdd || !gallery.canDrag) return
                            if (!gallery.dragKey) {
                                if (Math.abs(mouse.x - pressPoint.x) + Math.abs(mouse.y - pressPoint.y) < 8) return
                                gallery.dragShape = Layout.previewTile(card.modelData, gallery.sizeFor(card.modelData))
                                gallery.dragKey = card.modelData
                                gallery.dragStarted(gallery.dragKey, gallery.dragShape.size)
                            }
                            gallery.pointer = mapToItem(gallery.dragSurface, mouse.x, mouse.y)
                            gallery.dragPosition(gallery.pointer)
                        }
                        onReleased: mouse => {
                            if (gallery.dragKey) {
                                gallery.pointer = mapToItem(gallery.dragSurface, mouse.x, mouse.y)
                                gallery.dragPosition(gallery.pointer)
                                gallery.clearDrag(true)
                            }
                        }
                        onCanceled: gallery.clearDrag(false)
                        onDoubleClicked: if (card.canAdd) gallery.addRequested(card.modelData, gallery.sizeFor(card.modelData))
                    }
                    LibraryButton {
                        anchors.right: parent.right; anchors.top: parent.top
                        anchors.rightMargin: 5; anchors.topMargin: 5
                        width: 25; height: 25
                        text: Tr.t(card.canAdd ? "Add" : "Already added") + " · " + Tr.t(card.control.label)
                        symbol: card.canAdd ? "add" : "check"; glyph: card.canAdd ? "+" : "✓"
                        enabled: card.canAdd
                        onClicked: gallery.addRequested(card.modelData, gallery.sizeFor(card.modelData))
                    }
                }
            }
        }
    }
    Item {
        id: sizes
        x: 14; y: parent.height - height - 10; width: parent.width - 28; height: 32
        visible: gallery.selection !== "" && gallery.available.includes(gallery.selection)
        Rectangle { width: parent.width; height: 1; color: gallery.colors.track }
        Row {
            anchors.centerIn: parent
            spacing: 5
            Repeater {
                model: sizes.visible ? Layout.controls[gallery.selection].sizes : []
                LibraryButton {
                    required property string modelData
                    width: 44; height: 25
                    text: modelData.replace("x", " × "); chosen: gallery.sizeFor(gallery.selection) === modelData
                    onClicked: gallery.changeSize(gallery.selection, modelData)
                }
            }
        }
    }
    Loader {
        parent: gallery.dragSurface
        active: !!gallery.dragKey
        z: 50
        readonly property var shape: gallery.dragShape
        x: gallery.pointer.x - width / 2; y: gallery.pointer.y - height / 2
        width: shape ? Math.min(152, shape.w * 54 + (shape.w - 1) * 5) : 0
        height: !shape ? 0 : Layout.compactAudio(shape, Look.golden) ? Layout.audioHeight : shape.h === 2 ? 90 : 49
        opacity: 0.83
        sourceComponent: ControlCenterTile {
            placement: parent.shape
            control: Layout.controls[placement.key]
            state: gallery.states[placement.key] || {}
            colors: gallery.colors
            sample: true
            enabled: false
        }
    }
}
