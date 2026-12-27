import QtQuick
import PonieShell.Backend 1.0

// Settings > DarkShadow bar: the style, position and size of the bar (rice-bar). What sits where: Bar layout.
Item {
    id: page
    readonly property var ctl: Window.window
    ProfileSection { id: cfg; name: "bar" }
    readonly property var qb: cfg.data
    readonly property bool traySupported: typeof DockWindows !== "undefined" && !!DockWindows
        && typeof DockWindows.refreshTray === "function"
    readonly property var trayPins: Array.isArray(qb.tray_pins) ? qb.tray_pins : []
    property bool trayExpanded: false
    readonly property var trayChoices: {
        if (!traySupported || !trayExpanded) return []
        const seen = new Set()
        return JSON.parse(DockWindows.trayJson || "[]").filter(it => {
            if (!it.pin || seen.has(it.pin)) return false
            seen.add(it.pin)
            return true
        })
    }
    function pinTray(key, pinned) {
        if (trayPins.includes(key) === pinned) return
        setv("tray_pins", pinned ? trayPins.concat([key]) : trayPins.filter(id => id !== key))
    }
    function v(k, d) { return qb[k] !== undefined ? qb[k] : d }
    function setv(key, value) {
        const val = value
        if (cfg.set(key, val)) page.ctl.status = I18n.t("Applied")
    }

    readonly property var glyph: ({
        "launcher": "󰀻", "workspaces": "󰇘", "title": "󰖲", "media": "󰝚",
        "clock": "12:34", "tray": "󰕰", "volume": "󰕾", "network": "󰖩",
        "bluetooth": "󰂯", "battery": "󰁹 82%", "notifications": "󰂚", "power": "󰐥", "island": "12:34 \u25ac",
        "weather": "󰖙 7°", "sysmon": "󰄨 󰍛 󰋊", "music": "󰝚 ▂▅▃", "focus": "󱎫 24:13"
    })
    readonly property string wsText: page.v("ws_style", "dots") === "pacman" ? "\u25d6 \u2022 \u2022 \u2022" : (page.v("ws_style", "dots") === "letters" ? "A  B  C  D" : page.v("ws_style", "dots") === "numbers" ? "1  2  3  4" : "\u25cf  \u2022  \u2022  \u2022")
    readonly property var logos: [
        ["auto", "Auto", 0], ["apps", "Apps", 0xF003B], ["blackhole", "Black hole", -1], ["moon", "Moon", -2], ["tux", "Linux", 0xF17C], ["arch", "Arch", 0xF303],
        ["gentoo", "Gentoo", 0xF30D], ["fedora", "Fedora", 0xF30A], ["debian", "Debian", 0xF306], ["ubuntu", "Ubuntu", 0xF31B],
        ["nixos", "NixOS", 0xF313], ["cachyos", "CachyOS", 0xF385], ["endeavouros", "Endeavour", 0xF322], ["manjaro", "Manjaro", 0xF312],
        ["linuxmint", "Mint", 0xF30E], ["opensuse", "openSUSE", 0xF314], ["void", "Void", 0xF32E], ["alpine", "Alpine", 0xF300],
        ["pop", "Pop!_OS", 0xF32A], ["kali", "Kali", 0xF327], ["centos", "CentOS", 0xF304], ["raspbian", "Raspberry", 0xF315],
        ["elementary", "elementary", 0xF309], ["zorin", "Zorin", 0xF32F], ["nobara", "Nobara", 0xF380], ["artix", "Artix", 0xF31F],
        ["slackware", "Slackware", 0xF318], ["mageia", "Mageia", 0xF310], ["rocky", "Rocky", 0xF32B]
    ]
    readonly property string logoGlyph: {
        const k = page.v("logo", "auto")
        for (let i = 0; i < logos.length; i++) if (logos[i][0] === k && logos[i][2] > 0) return String.fromCodePoint(logos[i][2])
        return page.ctl && page.ctl.osGlyph ? page.ctl.osGlyph() : "\uf17c"
    }
    readonly property var lay: qb.layout ? qb.layout : ({ left: [], center: [], right: [] })
    readonly property string barStyle: v("style", "dynamic")
    readonly property string barPosition: v("position", "top")
    readonly property bool vertical: barPosition === "left" || barPosition === "right"
    readonly property int defaultWindowGap: {
        if (barStyle === "flat" || barStyle === "frame") return 0
        return barStyle === "edge" ? 3 : 8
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

            // ---------- live preview ----------
            Rectangle {
                id: prev
                visible: Prefs.previews
                width: parent.width
                height: page.vertical ? 320 : 128
                radius: M3.sq ? 0 : (M3.rL)
                clip: true
                border.width: 0
                border.color: M3.outlineVariant
                gradient: Gradient {
                    GradientStop { position: 0; color: M3.stageTop }
                    GradientStop { position: 1; color: M3.stageBottom }
                }
                readonly property string sty: { const x = page.barStyle; return x === "google" || (!M3.mac && !page.vertical && (x === "frame" || x === "floating")) ? "dynamic" : x }
                readonly property bool atTop: page.barPosition === "top" || page.barPosition === "right"
                readonly property real alpha: M3.mac ? (M3.reduceGlass ? 1 : M3.glassOpacity * transparency.shown) : page.v("opacity", 0.72)
                readonly property real h: 30 + (page.v("height", 38) - 38) * 0.5
                readonly property color pill: Qt.rgba(0.05, 0.05, 0.05, M3.mac ? alpha : Math.min(1, alpha + 0.12))

                Rectangle {
                    x: !page.vertical ? 60 : page.barPosition === "right" ? prev.width - width - gap : gap
                    readonly property real gap: pbar.edgeGap + (prev.h + windowGapSlider.shown) * pbar.scale
                    y: page.vertical ? 60 : prev.atTop ? pbar.y + pbar.height + windowGapSlider.shown : pbar.y - height - windowGapSlider.shown
                    width: page.vertical ? 50 : prev.width - 120; height: page.vertical ? prev.height - 120 : 50
                    radius: M3.sq ? 0 : 10
                    color: Qt.rgba(1, 1, 1, 0.05)
                }

                component PZone: Item {
                    id: pz
                    required property string side
                    property var mods: []
                    property bool soft: false
                    readonly property var customGroups: (M3.mac || page.vertical) && (prev.sty === "pills" || prev.sty === "islands")
                        ? undefined : (page.lay.groups || {})[side]
                    readonly property var groups: customGroups || (prev.sty === "pills" ? mods.map(m => [m]) : [mods])
                    visible: mods.length > 0
                    height: prev.h
                    implicitWidth: sections.width
                    width: implicitWidth
                    Row {
                        id: sections
                        anchors.centerIn: parent
                        spacing: 6
                        Repeater {
                            model: pz.groups
                            delegate: Rectangle {
                                id: group
                                required property var modelData
                                readonly property bool capsule: !(M3.mac && (prev.sty === "flat" || prev.sty === "island" || prev.sty === "frame" || prev.sty === "floating")) && (!!pz.customGroups || pz.soft || prev.sty === "pills")
                                width: modules.width + (capsule ? 18 : 0)
                                height: pz.height
                                radius: M3.sq ? 0 : height / 2
                                color: capsule ? prev.pill : "transparent"
                                border.width: capsule ? 1 : 0
                                border.color: Qt.rgba(1, 1, 1, 0.1)
                                Row {
                                    id: modules
                                    anchors.centerIn: parent
                                    spacing: 10
                                    Repeater {
                                        model: group.modelData
                                        delegate: T {
                                            kind: modelData === "clock" || modelData === "battery" || modelData === "workspaces" ? "" : "icon"
                                            text: modelData === "workspaces" ? page.wsText : modelData === "launcher" ? page.logoGlyph
                                                : page.glyph[modelData] || "•"
                                            font.pixelSize: 12
                                            color: "#e8e8ec"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Item {
                    id: pbar
                    readonly property bool flat: prev.sty === "flat" || prev.sty === "frame"
                    readonly property real edgeGap: page.defaultWindowGap
                    width: parent.width - (flat ? 0 : 24)
                    height: prev.h
                    rotation: page.vertical ? 90 : 0
                    scale: page.vertical ? Math.min(1, (prev.height - 2 * edgeGap) / Math.max(1, width)) : 1
                    readonly property real edgeCenter: edgeGap + height * scale / 2
                    x: page.vertical ? (prev.atTop ? prev.width - edgeCenter : edgeCenter) - width / 2 : flat ? 0 : 12
                    y: page.vertical ? (parent.height - height) / 2 : prev.atTop ? edgeGap : parent.height - height - edgeGap
                    Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    Rectangle {
                        anchors.fill: parent
                        visible: pbar.flat || prev.sty === "island" || prev.sty === "floating"
                        radius: M3.sq ? 0 : (prev.sty === "island" ? height / 2 : prev.sty === "floating" ? 18 : 0)
                        color: prev.pill
                        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.1)
                    }
                    readonly property real edge: prev.sty === "island" ? 14 : (prev.sty === "flat" ? 12 : 0)
                    // edge: each part hangs from the screen edge (the left and right parts reach the sides)
                    Repeater {
                        model: prev.sty === "edge" ? [pl0, pc0, pr0] : []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            visible: modelData.visible
                            x: index === 0 ? -12 : modelData.x - 8
                            width: index === 0 ? modelData.x + modelData.width + 20 : (index === 2 ? pbar.width - modelData.x + 20 : modelData.width + 16)
                            y: prev.atTop ? -pbar.edgeGap : -4; height: prev.h + pbar.edgeGap + 4
                            radius: M3.sq ? 0 : (12)
                            color: Qt.darker(prev.pill, 1.4)
                        }
                    }
                    PZone { id: pl0; side: "left"; x: pbar.edge; mods: page.lay.left || []; soft: prev.sty === "islands" || prev.sty === "notch" || prev.sty === "dynamic" || prev.sty === "edge" }
                    // notch: the middle grows out of the screen edge
                    PZone { id: pc0; side: "center"; x: (pbar.width - width) / 2; mods: page.lay.center || []; soft: prev.sty === "islands" || prev.sty === "notch" || prev.sty === "dynamic" || prev.sty === "edge"
                        readonly property bool notch: prev.sty === "notch"
                        y: notch && prev.atTop ? -pbar.edgeGap : 0
                        height: notch ? prev.h + pbar.edgeGap : prev.h
                        width: implicitWidth + (notch ? 30 : 0)
                    }
                    PZone { id: pr0; side: "right"; x: pbar.width - width - pbar.edge; mods: page.lay.right || []; soft: prev.sty === "islands" || prev.sty === "notch" || prev.sty === "dynamic" || prev.sty === "edge" }
                }
                T { text: I18n.t("Preview"); font.pixelSize: 10; color: M3.inkDim; anchors.right: parent.right; anchors.rightMargin: 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 8 }
            }

            // ---------- bar layout shortcut ----------
            Rectangle {
                width: parent.width; height: 62; radius: M3.sq ? 0 : (14)
                color: blMouse.containsMouse ? M3.surfaceHigh : M3.surfaceHigh
                border.width: 1; border.color: M3.outlineVariant
                Behavior on color { ColorAnimation { duration: 120 } }
                Column {
                    anchors.left: parent.left; anchors.leftMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    T { text: I18n.t("Bar layout"); font.pixelSize: 14; font.bold: true }
                    T { kind: "reading"; text: I18n.t("Arrange modules and edit their pill groups"); color: M3.inkDim; font.pixelSize: 12 }
                }
                T { kind: "icon"; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: ""; color: M3.inkDim }
                MouseArea { id: blMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.ctl.page = 3 }
            }

            SettingRow {
                id: traySettings
                visible: page.traySupported && !page.vertical
                label: I18n.t("Tray icons")
                desc: !page.lay.right?.includes("tray") && !page.lay.left?.includes("tray") && !page.lay.center?.includes("tray")
                      ? I18n.t("Add Tray in Bar layout to show pinned icons")
                      : page.trayExpanded && !page.trayChoices.length ? I18n.t("No tray icons available")
                      : I18n.t("Choose which icons stay on the bar")
                sym: "keep"; icon: "\uf08d"
                reserved: 40
                function toggle() {
                    page.trayExpanded = !page.trayExpanded
                    if (page.trayExpanded) DockWindows.refreshTray(true)
                }
                Accessible.role: Accessible.Button
                Accessible.name: label
                Accessible.onPressAction: toggle()
                Icon {
                    anchors.right: parent.right; anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    name: page.trayExpanded ? "expand_less" : "expand_more"
                    glyph: page.trayExpanded ? "\uf077" : "\uf078"
                    size: 19; color: M3.inkDim
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: traySettings.toggle()
                }
            }
            Repeater {
                model: traySettings.visible ? page.trayChoices : []
                delegate: ToggleRow {
                    required property var modelData
                    label: modelData.title.split(/\r?\n/)[0].trim()
                    iconSource: modelData.icon
                    sym: iconSource ? "" : "apps"
                    checked: page.trayPins.includes(modelData.pin)
                    lit: checked
                    onToggled: function(value) { page.pinTray(modelData.pin, value) }
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: label
                    Accessible.checked: checked
                    Accessible.onToggleAction: toggled(!checked)
                }
            }
            SectionTitle { text: I18n.t("Style") }
            // V6.80: the style is picked on Bar styles (with pictures): the old row of buttons here is gone
            Rectangle {
                width: parent.width; height: 62; radius: M3.sq ? 0 : (14)
                color: bsm.containsMouse ? M3.surfaceHigh : M3.surfaceC
                Behavior on color { ColorAnimation { duration: 120 } }
                Column {
                    anchors.left: parent.left; anchors.leftMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    T { text: I18n.t("Bar styles"); font.pixelSize: 14; font.bold: true }
                    T { kind: "reading"; text: I18n.t("The look of the bar and the workspaces, how they move, and what is on the bar"); color: M3.inkDim; font.pixelSize: 12 }
                }
                T { kind: "icon"; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: ""; color: M3.inkDim }
                MouseArea { id: bsm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.ctl.page = 45 }
            }
            // the island has a page of its own now
            Rectangle {
                width: parent.width; height: 62; radius: M3.sq ? 0 : (14)
                color: ilm.containsMouse ? M3.surfaceHigh : M3.surfaceC
                Behavior on color { ColorAnimation { duration: 120 } }
                Column {
                    anchors.left: parent.left; anchors.leftMargin: 18; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                    T { text: I18n.t("Dynamic island"); font.pixelSize: 14; font.bold: true }
                    T { kind: "reading"; text: I18n.t("What the island in the bar shows and grows into"); color: M3.inkDim; font.pixelSize: 12 }
                }
                T { kind: "icon"; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: ""; color: M3.inkDim }
                MouseArea { id: ilm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.ctl.page = 6 }
            }
            ToggleRow {
                visible: ["blackhole", "moon"].indexOf(page.v("logo", "auto")) >= 0
                label: I18n.t("The logo moves all the time")
                desc: I18n.t("Off: the black hole and the moon move while the pointer is on them. On, the bar is drawn again every frame of the screen")
                dflt: false; checked: page.v("logo_move", false) === true
                onToggled: function(x) { page.setv("logo_move", x ? "on" : "off") }
            }
            ToggleRow {
                visible: page.v("style", "dynamic") === "edge"
                label: I18n.t("Frame along the edge")
                desc: I18n.t("Edge style: the dark parts that join the bar to the screen edge. Off: only the pills stay")
                dflt: true; checked: page.v("edge_frame", true) !== false
                onToggled: function(x) { page.setv("edge_frame", x ? "on" : "off") }
            }
            ToggleRow {
                label: I18n.t("Auto-hide")
                desc: I18n.t("The bar slides away and windows get the space; point at the screen edge to bring it back")
                dflt: false; checked: page.v("autohide", false) === true
                onToggled: function(x) { page.setv("autohide", x ? "on" : "off") }
            }
            ToggleRow {
                label: I18n.t("Shadow")
                desc: I18n.t("A soft shadow under the bar so it floats above the wallpaper")
                dflt: true; checked: page.v("shadow", true) !== false
                onToggled: function(x) { page.setv("shadow", x ? "on" : "off") }
            }
            SegRow {
                label: I18n.t("App icon by the title")
                desc: I18n.t("The icon of the window's app, next to its title (the Window title module)")
                options: [ { label: I18n.t("Left"), value: "left" }, { label: I18n.t("Right"), value: "right" }, { label: I18n.t("Off"), value: "off" } ]
                dflt: "right"; current: page.v("title_icon", "right")
                onChosen: function(x) { page.setv("title_icon", x) }
            }
            SegRow {
                label: I18n.t("Position")
                desc: I18n.t("Which edge of the screen. Left and right: a standing bar (the window title and the island's cards stay with the top bar)")
                options: [ { label: I18n.t("Top"), value: "top" }, { label: I18n.t("Bottom"), value: "bottom" }, { label: I18n.t("Left"), value: "left" }, { label: I18n.t("Right"), value: "right" } ]
                dflt: "top"; current: page.v("position", "top")
                onChosen: function(x) { page.setv("position", x) }
            }
            SliderRow {
                id: windowGapSlider
                label: I18n.t(page.barPosition === "top" ? "Bottom margin of the bar" : "Gap towards windows")
                desc: I18n.t("Extra space between the bar and the window area")
                from: 0; to: 24; step: 1; unit: " px"
                dflt: page.defaultWindowGap
                value: Number.isFinite(page.qb.window_gap) ? page.qb.window_gap : dflt
                onCommitted: function(x) { page.setv("window_gap", Math.round(x)) }
            }
            SegRow {
                label: I18n.t("Size")
                desc: I18n.t("How tall the bar is")
                options: [ { label: I18n.t("Compact"), value: "32" }, { label: I18n.t("Normal"), value: "38" }, { label: I18n.t("Large"), value: "46" } ]
                current: String(page.v("height", 38))
                onChosen: function(x) { page.setv("height", x) }
            }
            SliderRow {
                visible: page.traySupported
                label: I18n.t("Tray icon size")
                desc: I18n.t("How big the app icons in the tray are")
                from: 12; to: 28; step: 1; decimals: 0
                dflt: 18; value: page.v("tray_size", 18)
                onCommitted: function(x) { page.setv("tray_size", Math.round(x)) }
            }
            SliderRow {
                id: transparency
                label: I18n.t("Transparency")
                desc: I18n.t("Lower is more see-through. Blur sits behind it when blur is on")
                from: 0.3; to: 1; step: 0.02; decimals: 2
                dflt: 0.72; value: page.v("opacity", 0.72)
                onCommitted: function(x) { page.setv("opacity", x.toFixed(2)) }
            }

            // ---------- launcher icon ----------
            SectionTitle { text: I18n.t("Launcher icon") }
            T { kind: "reading"; text: I18n.t("The button that opens the launcher. Auto picks the logo of the system you run."); color: M3.inkDim; font.pixelSize: 12 }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.logos
                    delegate: Rectangle {
                        readonly property bool sel: page.v("logo", "auto") === modelData[0]
                        width: 78; height: 72; radius: M3.sq ? 0 : (14)
                        color: sel ? M3.primary : (lgm.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                        border.width: 1; border.color: sel ? M3.primary : M3.outlineVariant
                        scale: lgm.pressed ? 0.94 : 1
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on scale { NumberAnimation { duration: 100 } }
                        Loader { active: modelData[2] === -1 && visible; anchors.horizontalCenter: parent.horizontalCenter; y: 6
                            sourceComponent: MoonLogo { size: 40; running: lgm.containsMouse } }
                        Loader { active: modelData[2] === -2 && visible; anchors.horizontalCenter: parent.horizontalCenter; y: 10; width: 34; height: 34
                            sourceComponent: Canvas { onPaint: { const c = getContext("2d"); c.reset(); c.fillStyle = "#eef0fa"; c.beginPath(); c.arc(17, 17, 11, 0, Math.PI * 2); c.fill()
                                c.globalCompositeOperation = "destination-out"; c.beginPath(); c.arc(21.5, 14.5, 9.5, 0, Math.PI * 2); c.fill() } } }
                        T { visible: modelData[2] >= 0; scaled: false; kind: modelData[2] === 0 ? "" : "icon"; anchors.horizontalCenter: parent.horizontalCenter; y: 12
                            text: modelData[2] === 0 ? "AUTO" : (modelData[2] > 0 ? String.fromCodePoint(modelData[2]) : "")
                            font.pixelSize: modelData[2] === 0 ? 13 : 24; font.bold: modelData[2] === 0
                            color: parent.sel ? M3.inkPrimary : "#F6F5F4" }
                        T { anchors.horizontalCenter: parent.horizontalCenter; y: 48; text: I18n.t(modelData[1]); font.pixelSize: 10
                            color: parent.sel ? M3.inkPrimary : M3.inkDim; width: parent.width - 8; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight }
                        MouseArea { id: lgm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.setv("logo", modelData[0]) }
                    }
                }
            }
            // the colors of the black hole / moon
            Column {
                visible: page.v("logo", "auto") === "blackhole" || page.v("logo", "auto") === "moon"
                width: parent.width
                spacing: 8
                topPadding: 6
                T { text: I18n.t("Logo color"); font.pixelSize: 14; font.weight: Font.Medium }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: [["default", "Default", "#ffb35c", "#a46bff"], ["white", "White", "#ffffff", "#9c9caa"],
                                ["gold", "Gold", "#ffb35c", "#ff8a3d"], ["ice", "Ice", "#7fd0ff", "#3d6bff"],
                                ["rose", "Rose", "#ff7aa8", "#8a3dff"], ["violet", "Violet", "#b58cff", "#5b3dff"],
                                ["theme", "Theme", M3.primary, M3.primaryContainer]]
                        delegate: Rectangle {
                            readonly property bool sel: page.v("logo_color", "default") === modelData[0]
                            width: lc.implicitWidth + 48; height: 36; radius: M3.sq ? 0 : (18)
                            color: sel ? M3.primary : (lcm.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                            border.width: 1; border.color: sel ? M3.primary : M3.outlineVariant
                            Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: M3.sq ? 0 : (9)
                                gradient: Gradient { GradientStop { position: 0; color: modelData[2] } GradientStop { position: 1; color: modelData[3] } } }
                            T { id: lc; x: 36; anchors.verticalCenter: parent.verticalCenter; text: I18n.t(modelData[1]); font.pixelSize: 12
                                color: parent.sel ? M3.inkPrimary : M3.ink }
                            MouseArea { id: lcm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.setv("logo_color", modelData[0]) }
                        }
                    }
                }
            }

        }
    }
}
