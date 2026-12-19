import QtQuick
import QtQuick.Effects

Item {
    id: page
    readonly property var ctl: Window.window
    // the "Make it yours" cards (the Settings tour points at them)
    property alias quickArea: quick

    readonly property string user: SettingsBackend.username
    property date now: new Date()
    property string uptime: ""
    function greeting() {
        const h = now.getHours()
        return h < 5 ? I18n.t("Good night") : (h < 12 ? I18n.t("Good morning") : (h < 18 ? I18n.t("Good afternoon") : I18n.t("Good evening")))
    }
    readonly property bool lite: ShellConfig.effectsConfig.lite
    function fxOpt(k) { return ShellConfig.effectsConfig[k] === true }
    function setOpt(k, v) { SettingsBackend.save("effects", k, JSON.stringify(v)) }
    function setLite(on) { SettingsBackend.save("effects", "lite", JSON.stringify(on)) }
    property string profile: SettingsBackend.powerMode("")
    readonly property var profiles: profile ? SettingsBackend.powerModes : []
    function setProfile(k) { profile = SettingsBackend.powerMode(k) }
    function updateUptime() {
        const t = SettingsBackend.uptime()
                const d = Math.floor(t / 86400), h = Math.floor(t % 86400 / 3600), m = Math.floor(t % 3600 / 60)
                page.uptime = (d > 0 ? d + "d " : "") + (h > 0 ? h + "h " : "") + m + "m"
    }
    Timer { interval: 60000; running: page.visible; repeat: true; triggeredOnStart: true; onTriggered: page.updateUptime() }
    Timer { interval: 15000; running: page.visible; repeat: true; triggeredOnStart: true; onTriggered: page.now = new Date() }
    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight + 60
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Behavior on contentY {
            enabled: !flick.dragging && !flick.flicking && !flickWheel.active
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        WheelScroll { id: flickWheel; flick: flick }

        Column {
            id: col
            x: 24
            y: 28
            width: flick.width - 48
            spacing: 12

            // ---------- hello: a tonal card with the time, your theme and the moon ----------
            Rectangle {
                id: hero
                width: parent.width
                height: 214
                radius: M3.sq ? 0 : (M3.rXL)
                color: M3.primaryContainer
                clip: true
                // calm shapes in the corner, they turn slowly
                // two soft shapes that slowly change form: a rounded square turns into a circle and back, a pill breathes
                Rectangle {
                    id: shapeA
                    width: 200; height: 200; x: parent.width - 300; y: -70
                    color: M3.alpha(M3.primary, 0.14)
                    radius: M3.sq ? 0 : (40)
                    SequentialAnimation on radius {
                        running: Prefs.animate && page.visible; loops: Animation.Infinite
                        NumberAnimation { to: 100; duration: 4200; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 40; duration: 4200; easing.type: Easing.InOutSine }
                    }
                    RotationAnimation on rotation { from: 0; to: 360; duration: 48000; loops: Animation.Infinite; running: Prefs.animate && page.visible }
                }
                // your shape (Appearance > Shapes), breathing near the moon
                Blob {
                    width: 92; height: 92; x: parent.width - 250; y: 110
                    kind: Prefs.accentShape
                    color: M3.alpha(M3.tertiary, 0.5)
                    RotationAnimation on rotation { from: 0; to: 360; duration: 30000; loops: Animation.Infinite; running: Prefs.animate && page.visible }
                    SequentialAnimation on scale {
                        running: Prefs.animate && page.visible; loops: Animation.Infinite
                        NumberAnimation { to: 1.1; duration: 2600; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.92; duration: 2600; easing.type: Easing.InOutSine }
                    }
                }
                Rectangle {
                    width: 150; height: 64; radius: M3.sq ? 0 : (32); x: parent.width - 360; y: 140; rotation: -24
                    color: M3.alpha(M3.tertiary, 0.22)
                    SequentialAnimation on scale {
                        running: Prefs.animate && page.visible; loops: Animation.Infinite
                        NumberAnimation { to: 1.12; duration: 3000; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.94; duration: 3000; easing.type: Easing.InOutSine }
                    }
                }
                MoonLogo {
                    id: homeLogo
                    objectName: "homeLogo"
                    anchors.right: parent.right; anchors.rightMargin: 26
                    anchors.verticalCenter: parent.verticalCenter
                    size: 200
                    running: Prefs.animate && page.visible
                }
                Column {
                    x: 28; y: 24
                    width: parent.width - 28 - 230
                    spacing: 6
                    T { text: I18n.t("WELCOME BACK"); font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2; color: M3.alpha(M3.inkPrimaryC, 0.75) }
                    T { kind: "title"; text: page.greeting() + ", " + page.user; font.pixelSize: 30; font.weight: Font.Medium; color: M3.inkPrimaryC
                        width: parent.width; elide: Text.ElideRight }
                    T { text: page.now.toLocaleDateString(I18n.loc, "dddd, d MMMM") + I18n.t("  \u00b7  ") + page.now.toLocaleTimeString(I18n.loc, "HH:mm")
                        color: M3.alpha(M3.inkPrimaryC, 0.8); font.pixelSize: 13 }
                    Flow {
                        width: parent.width
                        spacing: 6
                        topPadding: 4
                        Repeater {
                            model: [
                                { i: "\udb80\udfd8", t: "Theme \u00b7 " + page.ctl.colorMode },
                                { i: "\uf017", t: "Up " + page.uptime },
                                { i: page.ctl.osGlyph(), t: page.ctl.osName }
                            ]
                            delegate: Rectangle {
                                visible: modelData.t.length > 3
                                height: 28
                                width: chip.implicitWidth + 24
                                radius: M3.sq ? 0 : (14)
                                color: M3.alpha(M3.inkPrimaryC, 0.12)
                                Row {
                                    id: chip
                                    anchors.centerIn: parent
                                    spacing: 7
                                    T { kind: "icon"; text: modelData.i; font.pixelSize: 11; color: M3.inkPrimaryC; anchors.verticalCenter: parent.verticalCenter }
                                    T { text: modelData.t; font.pixelSize: 12; color: M3.inkPrimaryC; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                        }
                    }
                }
            }

            // Light mode, auto-hide and the stars: one group of switches right on Home
            ToggleRow {
                label: I18n.t("Light mode")
                desc: I18n.t("Running slow? No blur or shadows, widgets rest when a window covers them. Animations stay")
                icon: "\uf0e7"; sym: "bolt"; lit: page.lite
                checked: page.lite
                onToggled: function(v) { page.setLite(v) }
            }
            ToggleRow { visible: page.lite; label: I18n.t("Keep transparency"); desc: I18n.t("Keep transparency in Light mode"); checked: page.fxOpt("keep_blur"); onToggled: function(v) { page.setOpt("keep_blur", v) } }
            ToggleRow { visible: page.lite; label: I18n.t("Keep animations"); desc: I18n.t("Keep animations in Light mode"); checked: page.fxOpt("keep_anim"); onToggled: function(v) { page.setOpt("keep_anim", v) } }
            ToggleRow { visible: page.lite; label: I18n.t("Keep shadows"); desc: I18n.t("Keep shell shadows in Light mode"); checked: page.fxOpt("keep_shadows"); onToggled: function(v) { page.setOpt("keep_shadows", v) } }
            ToggleRow {
                label: I18n.t("Falling stars")
                desc: I18n.t("Comets falling across this window")
                icon: "\uf005"; sym: "auto_awesome"; lit: page.ctl.stars
                checked: page.ctl.stars
                onToggled: function(v) { page.ctl.setStars(v) }
            }

            SectionTitle { text: I18n.t("Make it yours") }

            Flow {
                id: quick
                width: parent.width
                spacing: 10
                Repeater {
                    model: [
                        { i: "\uf0f3", s: "notifications", t: "Notifications", d: "Popups & panel", p: 10 },
                        { i: "\uf0c9", s: "toolbar", t: "Bar", d: "Style, layout, workspaces", p: 2 },
                        { i: "\uf002", s: "apps", t: "Launcher", d: "Themes and styles", p: 7 },
                    ]
                    delegate: Rectangle {
                        width: (quick.width - 20) / 3
                        height: 80
                        radius: M3.sq ? 0 : (qMouse.pressed ? M3.rM : M3.rL)
                        color: qMouse.containsMouse ? M3.surfaceHigh : M3.surfaceC
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Behavior on radius { NumberAnimation { duration: 160 } }
                        Rectangle {
                            id: qi
                            x: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 44; radius: M3.sq ? 0 : (qMouse.containsMouse ? 14 : 22)
                            color: M3.secondaryContainer
                            Behavior on radius { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
                            Icon { anchors.centerIn: parent; name: modelData.s || ""; glyph: modelData.i; size: 20; color: M3.inkSecondaryC }
                        }
                        Column {
                            anchors.left: qi.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            T { text: modelData.t; font.pixelSize: 13; font.bold: true; width: parent.width; elide: Text.ElideRight }
                            T { kind: "reading"; text: modelData.d; font.pixelSize: 11; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                        }
                        MouseArea {
                            id: qMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.p >= 0) page.ctl.page = modelData.p
                            }
                        }
                    }
                }
            }

            SectionTitle { text: I18n.t("Settings"); sub: I18n.t("The things you change most. They apply right away.") }

            // Profiles: Performance, Balanced, Power saver
            Item {
                id: profBox
                width: parent.width
                visible: page.profiles.length > 0
                height: page.profiles.length > 0 ? 120 : 84
                Row {
                    id: profHead
                    spacing: 8
                    T { text: I18n.t("Profiles"); font.pixelSize: 14; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                    T { kind: "reading"; text: page.profiles.length > 0 ? I18n.t("How fast this computer runs, and how much power it uses") : ""; color: M3.inkDim; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                }
                Row {
                    visible: page.profiles.length > 0
                    y: 28
                    width: parent.width
                    spacing: 10
                    Repeater {
                        model: [
                            { k: "performance", i: "\udb81\udcc5", t: "Performance", d: "Fastest, uses more power" },
                            { k: "balanced", i: "\udb81\uddd1", t: "Balanced", d: "Good for everyday use" },
                            { k: "power-saver", i: "\udb80\udf2a", t: "Power saver", d: "Quiet, longest battery" }
                        ].filter(function(m) { return page.profiles.indexOf(m.k) >= 0 })
                        delegate: Rectangle {
                            id: pc
                            readonly property bool on: page.profile === modelData.k
                            width: (profBox.width - 10 * (page.profiles.length - 1)) / Math.max(1, page.profiles.length)
                            height: 84
                            radius: M3.sq ? 0 : (14)
                            color: on ? M3.primary : (pMouse.containsMouse ? "#1b1b1d" : M3.surfaceC)
                            border.width: 1
                            border.color: on ? M3.primary : (pMouse.containsMouse ? M3.outline : M3.outlineVariant)
                            Behavior on color { ColorAnimation { duration: 160 } }
                            Rectangle {
                                id: pi
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 42; height: 42; radius: M3.sq ? 0 : (13)
                                color: pc.on ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.06)
                                T { kind: "icon"; anchors.centerIn: parent; text: modelData.i; font.pixelSize: 19; color: pc.on ? M3.inkPrimary : "#F6F5F4" }
                            }
                            Column {
                                anchors.left: pi.right
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                T { text: modelData.t; font.pixelSize: 14; font.bold: true; color: pc.on ? M3.inkPrimary : "#F6F5F4"; width: parent.width; elide: Text.ElideRight }
                                T { kind: "reading"; text: modelData.d; font.pixelSize: 11; color: pc.on ? "#3a3a3e" : M3.inkDim; width: parent.width; elide: Text.ElideRight }
                            }
                            MouseArea {
                                id: pMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.setProfile(modelData.k)
                            }
                        }
                    }
                }
            }
            SliderRow {
                id: sizeRow
                label: I18n.t("Window size")
                desc: I18n.t("Make this Settings window smaller or bigger")
                from: 75; to: 150; step: 5; unit: " %"
                value: Math.round(Prefs.size * 100)
                onCommitted: function(v) { Prefs.setSize(v / 100) }
            }

            // preview: the screen, and this Settings window on it, as big as the slider says (moves while you drag)
            Rectangle {
                id: szPrev
                width: parent.width
                height: 168
                radius: M3.sq ? 0 : (12)
                color: M3.surfaceC
                border.width: 1
                border.color: M3.outlineVariant
                readonly property var scr: page.ctl.screen
                readonly property real sw: scr ? scr.width : 1920
                readonly property real sh: scr ? scr.height : 1080
                readonly property real k: sizeRow.shown / 100
                readonly property real ww: Prefs.winW(sw, k)
                readonly property real wh: Prefs.winH(sh, k)

                Rectangle {
                    id: mon
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    height: 136
                    width: Math.min(260, Math.round(height * szPrev.sw / szPrev.sh))
                    radius: M3.sq ? 0 : (6)
                    color: "#0b0b0d"
                    border.width: 2
                    border.color: "#3a3a40"
                    clip: true
                    gradient: Gradient {
                        GradientStop { position: 0; color: M3.stageTop }
                        GradientStop { position: 1; color: M3.stageBottom }
                    }
                    // the bar
                    Rectangle { x: 0; y: 0; width: parent.width; height: 5; color: "#26262c" }
                    // the Settings window
                    Rectangle {
                        id: miniWin
                        width: Math.round(mon.width * szPrev.ww / szPrev.sw)
                        height: Math.round(mon.height * szPrev.wh / szPrev.sh)
                        x: Math.round((mon.width - width) / 2)
                        y: Math.round((mon.height - height) / 2)
                        radius: M3.sq ? 0 : (4)
                        color: M3.surfaceC
                        border.width: 1
                        border.color: M3.inkDim
                        Rectangle { x: 0; y: 0; width: Math.round(parent.width * 0.26); height: parent.height; color: "#1c1c1f"; radius: M3.sq ? 0 : (4) }
                        Repeater {
                            model: 5
                            Rectangle {
                                x: 4; y: 8 + index * 9
                                width: Math.round(miniWin.width * 0.26) - 8
                                height: 4; radius: M3.sq ? 0 : (2)
                                color: index === 0 ? M3.primary : "#3a3a40"
                            }
                        }
                        Repeater {
                            model: 4
                            Rectangle {
                                x: Math.round(miniWin.width * 0.26) + 6
                                y: 8 + index * Math.round(miniWin.height * 0.2)
                                width: Math.round(miniWin.width * 0.74) - 12
                                height: Math.max(6, Math.round(miniWin.height * 0.14)); radius: M3.sq ? 0 : (3)
                                color: "#202024"
                            }
                        }
                        Behavior on width { enabled: !sizeRow.dragging; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on height { enabled: !sizeRow.dragging; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }
                }
                Column {
                    anchors.left: mon.right
                    anchors.leftMargin: 20
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    T { text: Math.round(szPrev.ww) + I18n.t(" \u00d7 ") + Math.round(szPrev.wh) + I18n.t(" px"); font.pixelSize: 20; font.bold: true }
                    T { kind: "reading"; text: Math.round(szPrev.ww * 100 / szPrev.sw) + I18n.t(" % of the screen width, ") + Math.round(szPrev.wh * 100 / szPrev.sh) + I18n.t(" % of its height"); color: M3.inkDim; font.pixelSize: 11; width: parent.width; wrapMode: Text.WordWrap }
                    T { kind: "reading"; text: I18n.t("Preview: the small window follows the slider. It is applied when you let go."); color: M3.inkDim; font.pixelSize: 11; width: parent.width; wrapMode: Text.WordWrap }
                }
            }
            ToggleRow {
                label: I18n.t("Animations")
                desc: I18n.t("Windows and workspaces move smoothly. Off is the lightest")
                checked: page.ctl.ha.enabled !== false
                onToggled: function(v) { page.ctl.setAnim("enabled", v) }
            }

            SectionTitle { text: I18n.t("Previews"); sub: I18n.t("The live pictures at the top of some pages.") }
            ToggleRow {
                label: I18n.t("Show previews")
                desc: I18n.t("Bar, Launcher, Notifications and Cursors show a small live picture of your choices")
                checked: Prefs.previews
                onToggled: function(v) { Prefs.setPreviews(v) }
            }

            SectionTitle { text: I18n.t("Scrolling"); sub: I18n.t("How fast pages move. Try it in the box.") }

            SliderRow {
                label: I18n.t("Settings scroll speed")
                desc: I18n.t("Wheel and touchpad scrolling in this window")
                from: 0.3; to: 3; step: 0.05; decimals: 2; unit: "x"
                value: Prefs.scroll
                onCommitted: function(v) { Prefs.setScroll(v) }
            }
            // a small place to feel the speed
            Rectangle {
                width: parent.width
                height: 128
                radius: M3.sq ? 0 : (12)
                color: M3.surfaceC
                border.width: 1
                border.color: M3.outlineVariant
                Column {
                    x: 16; y: 14
                    width: 190
                    spacing: 4
                    T { text: I18n.t("Try it"); font.pixelSize: 14 }
                    T { kind: "reading"; text: I18n.t("Scroll in the box. The speed above changes how far one notch goes."); color: M3.inkDim; font.pixelSize: 11; width: parent.width; wrapMode: Text.WordWrap }
                }
                Rectangle {
                    x: 226; y: 12
                    width: parent.width - 226 - 14
                    height: parent.height - 24
                    radius: M3.sq ? 0 : (9)
                    color: "#0e0e0f"
                    border.width: 1
                    border.color: M3.outlineVariant
                    clip: true
                    Flickable {
                        id: tryFlick
                        anchors.fill: parent
                        anchors.margins: 1
                        contentWidth: width
                        contentHeight: tryCol.height + 12
                        boundsBehavior: Flickable.StopAtBounds
                        Behavior on contentY { enabled: !tryFlick.dragging && !tryFlick.flicking && !tryFlickWheel.active; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        WheelScroll { id: tryFlickWheel; flick: tryFlick; outer: flickWheel }
                        Column {
                            id: tryCol
                            x: 10; y: 6
                            width: parent.width - 28
                            Repeater {
                                model: 40
                                delegate: Rectangle {
                                    width: tryCol.width; height: 26; radius: M3.sq ? 0 : (6)
                                    color: index % 2 === 0 ? Qt.rgba(1, 1, 1, 0.035) : "transparent"
                                    T { x: 8; anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Line ") + (index + 1); font.pixelSize: 12; color: "#9a9aa2" }
                                }
                            }
                        }
                    }
                    // where you are
                    Rectangle {
                        x: parent.width - 6; width: 3; radius: M3.sq ? 0 : (1.5)
                        y: 4 + (parent.height - 8 - height) * (tryFlick.contentHeight > tryFlick.height ? tryFlick.contentY / (tryFlick.contentHeight - tryFlick.height) : 0)
                        height: Math.max(16, (parent.height - 8) * tryFlick.height / Math.max(1, tryFlick.contentHeight))
                        color: "#5a5a60"
                    }
                }
            }

        }
    }
}
