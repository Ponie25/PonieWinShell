import QtQuick

// DesktopPage.qml @ f311fd2. Only the controls with Windows consumers.
Item {
    id: page
    readonly property var dst: ShellConfig.desktopConfig
    function dset(section, key, value) {
        if (!ShellConfig.desktopCommand([section, key, value])) Window.window.status = I18n.t("That did not work")
    }
    readonly property var widgets: [
        { key: "weather", label: I18n.t("Weather"), icon: "", desc: I18n.t("Temperature and sky") },
        { key: "media", label: I18n.t("Media player"), icon: "", desc: I18n.t("Now playing + controls") },
        { key: "resources", label: I18n.t("Resources"), icon: "", desc: I18n.t("CPU, RAM and GPU") },
        { key: "usercard", label: I18n.t("User card"), icon: "", desc: I18n.t("Greeting and date") },
        { key: "calendar", label: I18n.t("Calendar"), icon: "", desc: I18n.t("Month view") },
        { key: "visualizer", label: I18n.t("Visualizer"), icon: "\uf001", desc: I18n.t("See-through, at the bottom") },
        { key: "battery", label: I18n.t("Battery"), icon: "\uf240", desc: I18n.t("Charge and time left") },
        { key: "todo", label: I18n.t("To-do"), icon: "\uf14a", desc: I18n.t("Tasks to tick off") },
        { key: "focus", label: I18n.t("Focus timer"), icon: "\uf017", desc: I18n.t("Work and break timer") },
        { key: "notes", label: I18n.t("Note"), icon: "\uf249", desc: I18n.t("A note on the desktop") },
        { key: "gauge", label: I18n.t("Gauge"), icon: "\uf4bc", desc: I18n.t("CPU, RAM, GPU or heat in a soft shape") },
        { key: "date", label: I18n.t("Date"), icon: "\uf073", desc: I18n.t("Today in a flower or cookie shape") },
        { key: "sky", label: I18n.t("Sky"), icon: "\uf0c2", desc: I18n.t("The weather as a tilted pill") },
        { key: "nowring", label: I18n.t("Now playing"), icon: "\uf001", desc: I18n.t("The song in a round label") },
        { key: "player", label: I18n.t("Player"), icon: "\uf144", desc: I18n.t("Cover, seek line and buttons") },
        { key: "playpill", label: I18n.t("Play button"), icon: "\uf04b", desc: I18n.t("A big cookie to play and pause") },
        { key: "lyrics", label: I18n.t("Lyrics"), icon: "\uf075", desc: I18n.t("The words in time with the song") },
        { key: "storage", label: I18n.t("Storage"), icon: "\uf0a0", desc: I18n.t("Used and free disk space") },
        { key: "trio", label: I18n.t("CPU · GPU · RAM"), icon: "\uf2db", desc: I18n.t("Three small shapes") },
        { key: "forecast", label: I18n.t("Forecast"), icon: "\uf0c2", desc: I18n.t("Now, how it feels and the next hours") },
        { key: "music", label: I18n.t("Music card"), icon: "\uf001", desc: I18n.t("Cover and buttons; opens to the lyrics") },
        { key: "datepill", label: I18n.t("Date & time"), icon: "\uf017", desc: I18n.t("A slim pill with the date and the time") },
        { key: "wpills", label: I18n.t("Weather pills"), icon: "\uf0c2", desc: I18n.t("The weather as a stack of pills") },
        { key: "progress", label: I18n.t("Progress"), icon: "\uf252", desc: I18n.t("How much of the day, week, month and year is gone") }
    ]
    function wv(id, key, d) { const w = page.dst.widgets; return w && w[id] && w[id][key] !== undefined ? w[id][key] : d }
    function dwset(id, key, value) { ShellConfig.desktopCommand(["wset", id, key, value]) }
    function wOn(k) {
        const w = page.dst.widgets
        return w && w[k] ? w[k].enabled === true : false
    }
    function cv(k, d) {
        const c = page.dst.clock
        return c && c[k] !== undefined ? c[k] : d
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

            SectionTitle { text: I18n.t("Widgets") }
            // the widget editor on the desktop (Settings closes so you can see it)
            Rectangle {
                visible: inShell
                width: parent.width
                height: 72
                radius: M3.sq ? 0 : (14)
                color: edMouse.containsMouse ? M3.surfaceHigh : M3.surfaceC
                border.width: 1
                border.color: M3.surfaceHighest
                Behavior on color { ColorAnimation { duration: 140 } }
                Rectangle {
                    x: 16; anchors.verticalCenter: parent.verticalCenter
                    width: 42; height: 42; radius: M3.sq ? 0 : (12)
                    color: "#F6F5F4"
                    T { kind: "icon"; anchors.centerIn: parent; text: "\uf044"; font.pixelSize: 17; color: "#0d0d0d" }
                }
                Column {
                    x: 72; anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    T { text: I18n.t("Edit widgets"); font.pixelSize: 15; font.bold: true }
                    T { kind: "reading"; text: I18n.t("Add, move, resize and style widgets right on your desktop"); font.pixelSize: 12; color: M3.inkDim }
                }
                T { kind: "icon"; anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter; text: "\uf054"; color: M3.inkDim }
                MouseArea {
                    id: edMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (ShellConfig.desktopCommand(["edit", "on"])) page.Window.window.close()
                    }
                }
            }
            T {
                width: parent.width
                text: I18n.t("Switch a widget on to put it on the desktop. Edit widgets opens the editor on your desktop: add widgets, drag them, pull a corner to resize, change style and opacity.")
                color: M3.inkDim
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            Flickable {
                id: rowFlick
                width: parent.width
                height: 150
                contentWidth: wrow.width
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick

                Behavior on contentX {
                    enabled: !rowFlick.dragging && !rowFlick.flicking && !rowFlickWheel.active
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                WheelScroll { id: rowFlickWheel; flick: rowFlick; horizontal: true; outer: flickWheel }

                Row {
                    id: wrow
                    spacing: 10
                    Repeater {
                        model: page.widgets
                        delegate: Rectangle {
                            id: card
                            width: 172
                            height: 146
                            radius: M3.sq ? 0 : (14)
                            readonly property bool on: page.wOn(modelData.key)
                            color: cardMouse.containsMouse ? M3.surfaceHigh : M3.surfaceC
                            border.width: 1
                            border.color: card.on ? M3.primary : M3.outlineVariant
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on border.color { ColorAnimation { duration: 200 } }

                            MouseArea {
                                id: cardMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.dset("widget", modelData.key, card.on ? "off" : "on")
                            }
                            Rectangle {
                                x: 14
                                y: 14
                                width: 40
                                height: 40
                                radius: M3.sq ? 0 : (12)
                                color: card.on ? M3.primary : M3.surfaceHighest
                                Behavior on color { ColorAnimation { duration: 200 } }
                                T { anchors.centerIn: parent; text: modelData.icon; font.pixelSize: 18; color: card.on ? M3.inkPrimary : "#F6F5F4" }
                            }
                            Column {
                                x: 14
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 14
                                spacing: 3
                                T { text: modelData.label; font.pixelSize: 14; font.bold: true }
                                T { text: modelData.desc; font.pixelSize: 10; color: M3.inkDim }
                            }
                            Tog {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                y: 22
                                checked: card.on
                                onToggled: function(v) { page.dset("widget", modelData.key, v ? "on" : "off") }
                            }
                        }
                    }
                }
            }

            ToggleRow {
                label: I18n.t("Auto-hide widgets")
                desc: I18n.t("Hide them while a tiled window is open on the screen; floating windows (Settings, pop-ups) leave them alone. Lighter on the computer")
                checked: page.dst.autoHide === true
                onToggled: v => ShellConfig.desktopCommand(["auto-hide", v ? "on" : "off"])
            }
            SliderRow {
                label: I18n.t("Transparency of the widgets")
                desc: I18n.t("How much of the wallpaper shows through the cards")
                from: 0; to: 80; step: 5; decimals: 0; unit: "%"
                value: Math.round((1 - (page.dst.widgetOpacity !== undefined ? Number(page.dst.widgetOpacity) : 1)) * 100)
                onCommitted: function(x) {
                    const o = (1 - x / 100).toFixed(2)
                    ShellConfig.desktopCommand(["widgets-opacity", o])
                }
            }
            SegRow {
                label: I18n.t("Frame rate")
                desc: I18n.t("Optional lower limit for rotating shapes and the visualizer. The shell limit is in Motion.")
                options: [{ label: "30", value: "30" }, { label: "60", value: "60" }, { label: "120", value: "120" }, { label: I18n.t("Follow shell"), value: "0" }]
                current: String(page.dst.fps !== undefined ? page.dst.fps : 0)
                onChosen: function(v) {
                    ShellConfig.desktopCommand(["widgets-fps", v])
                }
            }
            Row {
                spacing: 8
                Pill { label: I18n.t("Reset widget positions"); onClicked: ShellConfig.desktopCommand(["reset-pos"]) }
            }
            // ---------- visualizer ----------
            SectionTitle { text: I18n.t("Visualizer") }
            SegRow {
                label: I18n.t("Style")
                desc: I18n.t("Round bars, a mirror, a wave or dots")
                options: [{ label: I18n.t("Bars"), value: "bars" }, { label: I18n.t("Mirror"), value: "mirror" }, { label: I18n.t("Wave"), value: "wave" }, { label: I18n.t("Dots"), value: "dots" }, { label: I18n.t("Liquid"), value: "liquid" }, { label: I18n.t("Orb"), value: "orb" }]
                current: page.wv("visualizer", "style", "bars")
                onChosen: function(v) { page.dwset("visualizer", "style", v) }
            }
            SegRow {
                label: I18n.t("Color")
                desc: I18n.t("Your Theme color, a gradient from it, rainbow, or white (black on a light wallpaper)")
                options: [{ label: I18n.t("Theme"), value: "accent" }, { label: I18n.t("Gradient"), value: "gradient" }, { label: I18n.t("Rainbow"), value: "rainbow" }, { label: I18n.t("White / black"), value: "mono" }]
                current: page.wv("visualizer", "color", "accent")
                onChosen: function(v) { page.dwset("visualizer", "color", v) }
            }
            SegRow {
                label: I18n.t("Direction")
                desc: I18n.t("Grow up from the bottom, or hang down from the top")
                options: [{ label: I18n.t("Up"), value: "off" }, { label: I18n.t("Down"), value: "on" }]
                current: (page.wv("visualizer", "flip", false) === true || page.wv("visualizer", "flip", false) === "on") ? "on" : "off"
                onChosen: function(v) { page.dwset("visualizer", "flip", v) }
            }
            SectionTitle { text: I18n.t("Clock") }

            ToggleRow {
                label: I18n.t("Enable")
                desc: I18n.t("Show a clock on the desktop")
                dflt: false; checked: page.cv("enabled", false) === true
                onToggled: function(v) { page.dset("clock", "enabled", v ? "on" : "off") }
            }
            SegRow {
                label: I18n.t("Clock style")
                desc: I18n.t("Look of the desktop clock")
                options: [
                    { label: I18n.t("Expressive"), value: "expressive" },
                    { label: I18n.t("Stacked"), value: "stacked" },
                    { label: I18n.t("Shape"), value: "shape" },
                    { label: I18n.t("Analog"), value: "analog" }
                ]
                current: ({ digital: "stacked", line: "expressive", cookie: "shape", pixel: "expressive" })[page.cv("style", "expressive")] || page.cv("style", "expressive")
                onChosen: function(v) { page.dset("clock", "style", v) }
            }
        }
    }
}
