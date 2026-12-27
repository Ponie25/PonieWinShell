import ".." as Desktop
import QtQuick
import "../DockLayout.js" as DockLayout

Item {
    id: page
    readonly property var ctl: Window.window
    readonly property var diskState: ShellConfig.desktopConfig
    readonly property var entries: visible ? JSON.parse(DockLauncher.apps) : []
    onVisibleChanged: if (visible) DockLauncher.start()
    Component.onCompleted: if (visible) DockLauncher.start()
    Desktop.DockConfigEdits { id: dockEdits; backend: ShellConfig; saved: page.diskState.dock }
    function dset(section, key, value) { ShellConfig.setDesktop(section, key, JSON.stringify(value)) }
    function dv(k, d) {
        const c = dockEdits.config
        return c[k] !== undefined ? c[k] : d
    }
    readonly property var dockItems: dockStyle === "groups" ? DockLayout.apps(dv("apps", []), page.entries,
        DockWindows ? DockWindows.windows : [], id => page.entry(id)) : []
    function artwork(app) {
        const name = app.entry ? (app.entry.icon || "") : app.key
        return "image://winicon/" + (app.entry ? name : (app.tl ? app.tl.icon : "application-x-executable"))
    }
    readonly property string dockStyle: dv("style", "floating")
    readonly property string dockEdge: dv("position", "bottom")
    readonly property bool dockVertical: dockEdge === "left" || dockEdge === "right"
    readonly property string dockBackgroundKey: dockStyle === "minimal" ? "minimalBackground" : "background"
    readonly property bool dockBackgroundDefault: dockStyle !== "minimal"
    readonly property bool dockBackground: dv(dockBackgroundKey, dockBackgroundDefault) === true
    readonly property string dockOpacityKey: dockStyle === "groups" ? "groupOpacity"
        : (dockStyle === "minimal" ? "minimalOpacity" : "opacity")
    readonly property real dockOpacity: {
        const setting = dv(dockOpacityKey, null)
        const value = setting === null ? NaN : Number(setting)
        if (Number.isFinite(value)) return value
        return dockStyle === "groups" ? barAlpha : (dockStyle === "minimal" ? 0.95 : 0.78)
    }
    readonly property int previewIconSize: Math.round(14 + (iconSizeSlider.shown - 24) * 0.22)
    readonly property var barConfig: ShellConfig.barConfig
    readonly property bool barVertical: barConfig.position === "left" || barConfig.position === "right"
    readonly property bool barTonal: {
        const style = barConfig.style || "dynamic"
        return barVertical ? !["flat", "island", "islands", "pills", "notch"].includes(style)
            : ["dynamic", "google", "edge", "floating", "frame"].includes(style)
    }
    readonly property real barAlpha: {
        if (page.ctl.flat === true) return 1
        const opacity = Number.isFinite(barConfig.opacity) ? barConfig.opacity : 0.72
        return Math.min(1, opacity + (barTonal || M3.sq ? (barVertical ? 0.14 : 0.04) : 0))
    }
    readonly property var dockSample: [
        { symbol: "folder", glyph: "", ink: "#bfa5e5" },
        { symbol: "language", glyph: "", ink: "#ff9365" },
        { symbol: "sports_esports", glyph: "", ink: "#79b9ed" },
        { symbol: "chat", glyph: "", ink: "#c0a8e9", raised: true },
        { symbol: "terminal", glyph: "", ink: "#dbe2f1", active: true }
    ]
    readonly property string dockIconLook: {
        const mode = ((page.diskState || page.ctl.dst).icons || {}).look
        return mode && mode !== "auto" ? mode : dv("tint", false) ? "grey" : dv("shade", true) ? "tinted" : "original"
    }
    // ---------- pinned apps (the dock shows them first, in this order) ----------
    readonly property var pins: {
        const l = dv("apps", [])
        return l.filter(function(id) { return page.entry(id) !== null })
    }
    // pins whose app is gone: they take no row from the dock, they only wait here
    readonly property var gone: {
        const l = dv("apps", [])
        return l.filter(function(id) { return page.entry(id) === null })
    }
    property string q: ""
    function idOf(e) { return (e.id || "").replace(/\.desktop$/, "") }
    function entry(id) { return entries.find(e => e.id === id || e.startupClass === id) || null }
    // dropGone: "Remove them" writes the list as it is; everything else keeps the pins of apps that are not
    // installed in the file (an app you reinstall keeps its place, the dock skips it)
    function setPins(list, dropGone) { dockEdits.setApps(dropGone ? list : list.concat(gone)) }
    function pin(id) { dockEdits.setPin(id, true) }
    function unpin(id) { dockEdits.setPin(id, false) }
    function move(i, d) {
        const list = dv("apps", []).slice()
        const from = list.indexOf(pins[i]), to = list.indexOf(pins[i + d])
        if (from < 0 || to < 0) return
        list.splice(to, 0, list.splice(from, 1)[0])
        dockEdits.setApps(list)
    }
    readonly property var found: {
        const s = q.trim().toLowerCase()
        const l = page.entries.filter(function(e) { return !e.noDisplay && (s === "" || (e.name || "").toLowerCase().indexOf(s) >= 0) })
        return l.slice().sort(function(a, b) { return (a.name || "").localeCompare(b.name || "") }).slice(0, 48)
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 24
        anchors.topMargin: 6
        contentWidth: width
        contentHeight: col.implicitHeight + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Behavior on contentY {
            enabled: !flick.dragging && !flick.flicking && !flickWheel.active
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }
        WheelScroll { id: flickWheel; flick: flick }

        Column {
            id: col
            width: flick.width
            spacing: 10

            SectionTitle { text: I18n.t("Dock") }

            // Preview the selected dock style at its screen edge.
            Rectangle {
                width: parent.width
                height: page.dockVertical ? 204 : 150
                radius: M3.sq ? 0 : M3.rL
                clip: true
                gradient: Gradient {
                    GradientStop { position: 0; color: M3.stageTop }
                    GradientStop { position: 1; color: M3.stageBottom }
                }
                Rectangle { x: 40; y: 24; width: parent.width * 0.32; height: parent.height * 0.49
                    radius: M3.sq ? 0 : 10; color: Qt.rgba(1, 1, 1, 0.07) }
                Rectangle {
                    id: mockDock
                    readonly property bool side: page.dockVertical
                    readonly property bool full: page.dockStyle === "full"
                    readonly property bool grouped: page.dockStyle === "groups"
                    readonly property bool minimal: page.dockStyle === "minimal"
                    readonly property bool singles: page.dockStyle === "pills"
                    readonly property bool fill: page.dockBackground
                    readonly property color panelFill: M3.alpha(grouped && !page.barTonal && !M3.sq ? "#0d0d0d" : M3.surface,
                        page.ctl.flat || M3.minSolid ? 1 : opacitySlider.shown)
                    width: side ? 42 : (full ? parent.width : previewGroups.implicitWidth + 12)
                    height: side ? (full ? parent.height : previewGroups.implicitHeight + 10) : 44
                    x: side ? (page.dockEdge === "left" ? (full ? 0 : 12) : parent.width - width - (full ? 0 : 12))
                        : (parent.width - width) / 2
                    y: side ? (parent.height - height) / 2 : parent.height - height - (full ? 0 : 12)
                    radius: M3.sq || full ? 0 : Math.min(width, height) / 2
                    visible: page.dv("enabled", false)
                    color: fill && !grouped && !singles ? panelFill : "transparent"

                    Grid {
                        id: previewGroups
                        anchors.centerIn: parent
                        columns: mockDock.side ? 1 : 2
                        spacing: mockDock.grouped ? 8 : 0
                        Repeater {
                            model: mockDock.grouped ? [page.dockSample.slice(0, 3), page.dockSample.slice(3)] : [page.dockSample]
                            delegate: Rectangle {
                                id: previewPill
                                required property var modelData
                                readonly property int padding: mockDock.grouped ? 3 : 0
                                width: previewApps.implicitWidth + 2 * padding
                                height: previewApps.implicitHeight + 2 * padding
                                radius: M3.sq ? 0 : Math.min(width, height) / 2
                                color: mockDock.grouped && mockDock.fill ? mockDock.panelFill : "transparent"
                                Grid {
                                    id: previewApps
                                    anchors.centerIn: parent
                                    columns: mockDock.side ? 1 : 5
                                    spacing: 4
                                    Repeater {
                                        model: previewPill.modelData
                                        delegate: Rectangle {
                                            id: sampleTile
                                            required property var modelData
                                            width: page.previewIconSize + 9; height: width
                                            radius: M3.sq ? 0 : 7
                                            color: mockDock.singles || (mockDock.minimal && (modelData.active || modelData.raised))
                                                ? M3.alpha(modelData.active ? M3.primaryContainer : M3.surfaceHigh,
                                                    mockDock.minimal ? opacitySlider.shown : 1) : "transparent"
                                            Icon { name: sampleTile.modelData.symbol; glyph: sampleTile.modelData.glyph
                                                anchors.centerIn: parent; size: page.previewIconSize
                                                color: page.dockIconLook === "original" ? sampleTile.modelData.ink
                                                    : page.dockIconLook === "grey" ? M3.inkDim : M3.primary }
                                            Rectangle { visible: sampleTile.modelData.active === true
                                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                                width: 4; height: 4; radius: M3.sq ? 0 : 2; color: M3.primary }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                T {
                    anchors.centerIn: parent
                    visible: !page.dv("enabled", false)
                    text: I18n.t("Dock is off")
                    color: M3.inkDim
                    font.pixelSize: 13
                }
            }
            ToggleRow {
                label: I18n.t("Enable")
                desc: I18n.t("A minimal dock with your apps on a screen edge (bottom, left or right)")
                dflt: false; checked: page.dv("enabled", false) === true
                onToggled: function(v) { dockEdits.setKey("enabled", v) }
            }
            SegRow {
                label: I18n.t("Position")
                desc: I18n.t("Which screen edge the dock sits on")
                options: [{ label: I18n.t("Bottom"), value: "bottom" }, { label: I18n.t("Left"), value: "left" }, { label: I18n.t("Right"), value: "right" }]
                current: page.dv("position", "bottom") === "top" ? "bottom" : page.dv("position", "bottom")
                onChosen: function(x) { dockEdits.setKey("position", x) }
            }
            SegRow {
                label: I18n.t("Dock style")
                desc: I18n.t("Grouped pills use the bar's background and let you arrange apps and modules")
                options: [
                    { label: I18n.t("Floating"), value: "floating" }, { label: I18n.t("Pills"), value: "pills" },
                    { label: I18n.t("Full"), value: "full" }, { label: I18n.t("Minimal"), value: "minimal" },
                    { label: I18n.t("Grouped pills"), value: "groups" }
                ]
                dflt: "floating"; current: page.dockStyle
                onChosen: function(x) { dockEdits.setKey("style", x) }
            }
            DockLayoutEditor {
                width: parent.width
                visible: page.dockStyle === "groups"
                modules: DockLayout.parts(dockEdits.config)
                apps: page.dockItems
                savedGroups: page.dv("pillGroups", null)
                iconForApp: page.artwork
                onLayoutChanged: function(groups) { dockEdits.setGroups(groups) }
            }
            ToggleRow {
                label: I18n.t("Background")
                desc: I18n.t("Draw a panel behind the icons")
                dflt: page.dockBackgroundDefault; checked: page.dockBackground
                onToggled: function(v) { dockEdits.setKey(page.dockBackgroundKey, v) }
            }
            SliderRow {
                id: iconSizeSlider
                label: I18n.t("Icon size")
                desc: I18n.t("How big the app icons in the dock are")
                from: 24; to: 64; step: 1; unit: " px"
                dflt: M3.mac ? 48 : 34; value: Number(page.dv("iconSize", dflt))
                onCommitted: function(x) { dockEdits.setKey("iconSize", Math.round(x)) }
            }
            SliderRow {
                // Existing Dock magnify setting. RustyMacOS enables a 0.70 lens by default.
                visible: M3.golden
                label: I18n.t("Magnify Dock icons")
                desc: I18n.t("Set to 0% to turn off magnification.")
                from: 0; to: 100; step: 1; unit: "%"
                dflt: 70; value: Number(page.dv("magnify", dflt))
                onCommitted: function(x) { dockEdits.setKey("magnify", Math.round(x)) }
            }
            SliderRow {
                id: opacitySlider
                label: I18n.t("Opacity")
                desc: I18n.t(page.dockStyle === "minimal" ? "Adjust the opacity of the icon highlights and dock background" : "Lower is more see-through")
                from: 0.2; to: 1.0; step: 0.02; decimals: 2
                dflt: page.dockStyle === "groups" ? page.barAlpha : undefined
                value: page.dockOpacity
                onCommitted: function(x) {
                    const followBar = page.dockStyle === "groups" && Math.abs(x - page.barAlpha) < 0.001
                    dockEdits.setKey(page.dockOpacityKey, followBar ? "auto" : x.toFixed(2))
                }
            }
            ToggleRow {
                label: I18n.t("Hover to reveal")
                desc: I18n.t("Hide the dock and slide it in when the pointer touches its screen edge")
                dflt: true; checked: page.dv("hover", true) === true
                onToggled: function(v) { dockEdits.setKey("hover", v) }
            }
            ToggleRow {
                // only a dock that stays out can keep room: one that hides on hover is over the windows when it shows
                visible: page.dv("hover", true) !== true || page.dv("pinnedStartup", false) === true
                label: I18n.t("Keep room for it")
                desc: I18n.t("While the dock stays out, windows end next to it instead of under it (like the bar)")
                dflt: true; checked: page.dv("reserve", true) === true
                onToggled: function(v) { dockEdits.setKey("reserve", v) }
            }
            ToggleRow {
                label: I18n.t("Pinned on startup")
                desc: I18n.t("Start with the dock held open")
                dflt: false; checked: page.dv("pinnedStartup", false) === true
                onToggled: function(v) { dockEdits.setKey("pinnedStartup", v) }
            }

            SectionTitle { text: I18n.t("Buttons") }

            ToggleRow {
                label: I18n.t("Media player")
                desc: I18n.t("The song cover and a play / pause button in the dock")
                dflt: true; checked: page.dv("media", true) === true
                onToggled: function(v) { dockEdits.setKey("media", v) }
            }
            ToggleRow {
                label: I18n.t("Now playing text")
                desc: I18n.t("Write the song title and artist in the dock while something plays")
                dflt: true; checked: page.dv("nowText", true) === true
                onToggled: function(v) { dockEdits.setKey("nowText", v) }
            }
            ToggleRow {
                label: I18n.t("Show pin button")
                desc: I18n.t("Button that holds the dock open")
                dflt: true; checked: page.dv("pinButton", true) === true
                onToggled: function(v) { dockEdits.setKey("pinButton", v) }
            }
            ToggleRow {
                label: I18n.t("Show apps button")
                desc: I18n.t("Button that opens the app launcher")
                dflt: true; checked: page.dv("appsButton", true) === true
                onToggled: function(v) { dockEdits.setKey("appsButton", v) }
            }
            ToggleRow {
                label: I18n.t("App menu")
                desc: I18n.t("The apps button opens the dock's own app menu (with pins); off: it opens the launcher")
                dflt: true; checked: page.dv("appMenu", true) === true
                onToggled: function(v) { dockEdits.setKey("appMenu", v) }
            }

            // ---------- pinned apps ----------
            SectionTitle { text: I18n.t("Pinned apps"); sub: page.pins.length + I18n.t(" on the dock, in this order. Pin more below, or right-click an app in the dock's app menu.") }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.pins
                    delegate: Rectangle {
                        id: chip
                        readonly property var e: page.entry(modelData)
                        readonly property int pi: index
                        readonly property string pid: modelData
                        height: 52; width: pr.implicitWidth + 24; radius: M3.sq ? 0 : (26)
                        color: M3.secondaryContainer
                        Row {
                            id: pr
                            anchors.centerIn: parent
                            spacing: 6
                            Item { width: 34; height: 34; anchors.verticalCenter: parent.verticalCenter
                                Blob { anchors.fill: parent; kind: Prefs.accentShape; color: M3.alpha(M3.primary, 0.25) }
                                Image { anchors.centerIn: parent; width: 24; height: 24; sourceSize.width: 48; sourceSize.height: 48; source: "image://winicon/" + (chip.e ? chip.e.icon : "application-x-executable") } }
                            T { text: chip.e ? chip.e.name : chip.pid; font.pixelSize: 13; color: M3.inkSecondaryC; anchors.verticalCenter: parent.verticalCenter }
                            Repeater {
                                model: [{ s: "chevron_left", g: "‹", d: -1 }, { s: "chevron_right", g: "›", d: 1 }, { s: "close", g: "×", d: 0 }]
                                delegate: Rectangle {
                                    width: 26; height: 26; radius: M3.sq ? 0 : (13); anchors.verticalCenter: parent.verticalCenter
                                    color: bm.containsMouse ? M3.alpha(M3.ink, 0.12) : "transparent"
                                    Icon { anchors.centerIn: parent; name: modelData.s; glyph: modelData.g; size: 15; color: M3.inkSecondaryC }
                                    MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: modelData.d === 0 ? page.unpin(chip.pid) : page.move(chip.pi, modelData.d) }
                                }
                            }
                        }
                    }
                }
            }
            Field {
                width: parent.width
                placeholder: I18n.t("Search apps to pin ...")
                onTextChanged: page.q = text
            }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.found
                    delegate: Rectangle {
                        readonly property string aid: page.idOf(modelData)
                        readonly property bool on: page.pins.indexOf(aid) >= 0
                        width: ar.implicitWidth + 24; height: 44; radius: M3.sq ? 0 : (on ? 22 : 12)
                        color: on ? M3.primary : (am.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                        Behavior on radius { NumberAnimation { duration: M3.d(240); easing.type: M3.springy; easing.overshoot: 1.6 * Prefs.bounce } }
                        Behavior on color { ColorAnimation { duration: 160 } }
                        Row {
                            id: ar; anchors.centerIn: parent; spacing: 8
                            Image { width: 22; height: 22; sourceSize.width: 44; sourceSize.height: 44; anchors.verticalCenter: parent.verticalCenter; source: "image://winicon/" + modelData.icon }
                            T { text: modelData.name; font.pixelSize: 13; color: parent.parent.on ? M3.inkPrimary : M3.ink; anchors.verticalCenter: parent.verticalCenter }
                            Icon { name: "keep"; glyph: ""; size: 15; filled: parent.parent.on; visible: parent.parent.on || am.containsMouse; color: parent.parent.on ? M3.inkPrimary : M3.inkDim; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: parent.on ? page.unpin(parent.aid) : page.pin(parent.aid) }
                    }
                }
            }

            // V4.89: the dock's own tab and its icons live in Edit mode now (these two switches still work: they
            // hand the icons back to them)
            SettingRow {
                visible: page.gone.length > 0
                label: page.gone.length + I18n.t(" pinned apps are not installed")
                desc: I18n.t("They take no row on the dock. Install the app and it shows up, or take the pin away")
                reserved: 190
                Btn { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("Remove them"); sym: "delete"; icon: ""; variant: "tonal"
                    onClicked: page.setPins(page.pins, true) }
            }
            ToggleRow {
                label: I18n.t("Crop icon artwork to a circle")
                dflt: false
                checked: ((page.diskState || page.ctl.dst).icons || {}).crop === "circle"
                onToggled: function(v) { page.dset("icons", "crop", v ? "circle" : "none") }
            }
            ToggleRow {
                label: I18n.t("Tint app icons")
                desc: I18n.t("Paint icons in a single neutral tone")
                dflt: false; checked: page.dv("tint", false) === true
                onToggled: function(v) { dockEdits.setKey("tint", v); page.dset("icons", "look", "auto") }
            }
            ToggleRow {
                visible: page.dv("tint", false) !== true
                label: I18n.t("Match the wallpaper")
                desc: I18n.t("App icons take a shade of your wallpaper's color")
                dflt: true; checked: page.dv("shade", true) !== false
                onToggled: function(v) { dockEdits.setKey("shade", v); page.dset("icons", "look", "auto") }
            }

        }
    }
}
