import QtQuick
import LiquidGlass

// Settings > Notifications: who shows them, and how the pop-ups and the control center look: where they appear,
// how long they stay, the theme, text size, corners, transparency and blur. A live sample on top shows it all.
Item {
    id: page
    readonly property var ctl: Window.window
    ProfileSection { id: cfg; name: "notify" }
    readonly property var ns: cfg.data
    function v(k, d) { return ns[k] !== undefined ? ns[k] : d }
    function norm(value) { return value === "on" ? true : value === "off" ? false : value }
    function setv(key, value) {
        const val = key === "sound" ? value : norm(value)
        if (cfg.set(key, val)) page.ctl.status = I18n.t("Applied")
    }

    function hear(name, vol) { ShellConfig.previewNotification(name, vol) }

    // the themes, the same colors the shell uses (rice-desktop/NPal.qml)
    readonly property var themes: [
        { k: "shell", n: "DarkShadow", d: "Your theme color, softly" },
        { k: "graphite", n: "Graphite", d: "Neutral grey" },
        { k: "black", n: "Black", d: "Deep black, OLED" },
        { k: "slate", n: "Slate", d: "Cool blue grey" },
        { k: "tinted", n: "Tinted", d: "More of your color" },
        { k: "white", n: "Light", d: "Light cards, dark text" }
    ]
    readonly property real hue: { const h = Qt.color(M3.seed).hslHue; return h < 0 ? 0.55 : h }
    readonly property real sat: (Qt.color(M3.seed).hslHue < 0 || Qt.color(M3.seed).hslSaturation < 0.1) ? 0 : Math.max(0.35, Math.min(0.85, Qt.color(M3.seed).hslSaturation))
    function pal(k, a) {
        const light = k === "white"
        let s
        switch (k) {
        case "black": s = Qt.rgba(0, 0, 0, a); break
        case "graphite": s = Qt.rgba(0.16, 0.16, 0.17, a); break
        case "slate": s = Qt.hsla(0.6, 0.22, 0.17, a); break
        case "white": s = Qt.rgba(0.96, 0.96, 0.965, a); break
        case "tinted": s = Qt.hsla(hue, sat === 0 ? 0 : sat * 0.55, 0.17, a); break
        default: s = Qt.hsla(hue, sat === 0 ? 0 : 0.12, 0.1, a)
        }
        return {
            surface: s,
            fg: light ? "#13151A" : "#FAFBFF", dim: light ? "#414650" : "#D7DBE2",
            primary: light ? Qt.hsla(hue, sat, 0.36, 1) : Qt.hsla(hue, sat, 0.78, 1),
            container: light ? Qt.hsla(hue, sat * 0.5, 0.86, 1) : Qt.hsla(hue, sat * (k === "tinted" ? 0.55 : 0.35), 0.25, 1),
            inkContainer: light ? Qt.hsla(hue, sat, 0.2, 1) : Qt.hsla(hue, sat * 0.6, 0.88, 1),
            line: light ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.06)
        }
    }
    readonly property real requested: v("popup_opacity", 0.94)
    readonly property real effective: M3.liquid && M3.reduceGlass ? 1 : M3.mac ? requested * M3.glassOpacity : requested
    readonly property var cur: M3.golden ? ({
        surface: M3.alpha(M3.surface, effective), fg: M3.ink, dim: M3.inkDim,
        primary: M3.selection, container: M3.secondaryContainer,
        inkContainer: M3.ink, line: M3.hairline
    }) : pal(v("colors", "shell"), effective)

    // a sample pop-up in the chosen look
    component Sample: Rectangle {
        id: sp
        property var p: page.cur
        property bool small: false
        readonly property bool glass: !small && M3.liquid
        radius: M3.sq ? 0 : (page.v("radius", 22) + 4)
        color: sampleGlass.painted ? "transparent" : p.surface
        border.width: 1; border.color: p.line
        PanelGlass {
            id: sampleGlass
            clearTint: M3.golden ? M3.glassTint : -1
            on: sp.glass
            dark: M3.golden ? !M3.lightGlass : page.v("colors", "shell") !== "white"
            lensColor: null
            wallpaper: M3.glassWall
            reduce: M3.reduceGlass
            opacity: page.effective
        }
        Item {
            x: 14; y: 14; width: sp.small ? 32 : sp.glass ? 40 : 42; height: width
            Rectangle { visible: sp.glass; anchors.fill: parent; radius: width / 4; color: sp.p.line }
            Blob { visible: !sp.glass; anchors.fill: parent; kind: Prefs.accentShape; color: sp.p.container }
            Icon { anchors.centerIn: parent; name: "notifications"; glyph: ""; size: sp.small ? 15 : 19; filled: true; color: sp.glass ? sp.p.fg : sp.p.inkContainer }
        }
        Column {
            x: sp.small ? 56 : 68; y: 13; width: parent.width - x - (sp.glass ? 44 : 14)
            spacing: 2
            T { scaled: false; text: I18n.t("Messages  ·  now"); font.pixelSize: sp.small ? 9 : Math.max(11, page.v("font_size", 14) - 2); color: sp.glass ? sp.p.fg : sp.p.dim }
            T { scaled: false; width: parent.width; elide: Text.ElideRight; text: I18n.t("Example text"); font.pixelSize: sp.small ? 11 : page.v("font_size", 14) + 1; font.weight: Font.DemiBold; color: sp.p.fg }
            T { scaled: false; width: parent.width; elide: Text.ElideRight; visible: !sp.small; text: I18n.t("Did you see the new notifications?"); font.pixelSize: page.v("font_size", 14); color: sp.p.fg }
            Row {
                visible: !sp.small && !sp.glass; spacing: 6; topPadding: 6
                Rectangle { width: r1.implicitWidth + 22; height: 28; radius: M3.sq ? 0 : (14); color: sp.p.container
                    T { id: r1; scaled: false; anchors.centerIn: parent; text: I18n.t("Reply"); font.pixelSize: 11; color: sp.p.inkContainer } }
                Rectangle { width: r2.implicitWidth + 22; height: 28; radius: M3.sq ? 0 : (14); color: sp.p.container
                    T { id: r2; scaled: false; anchors.centerIn: parent; text: I18n.t("Mark as read"); font.pixelSize: 11; color: sp.p.inkContainer } }
            }
        }
        Rectangle {
            visible: sp.glass
            anchors.right: parent.right; anchors.rightMargin: 12; y: 12
            width: 28; height: width; radius: width / 2; color: sp.p.line
            Icon { anchors.centerIn: parent; name: "close"; glyph: ""; size: 16; color: sp.p.fg }
        }
        Rectangle { visible: !sp.small; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; x: 18; width: (parent.width - 36) * 0.6; height: sp.glass ? 1 : 3; radius: M3.sq ? 0 : (2)
            color: Qt.rgba(sp.p.primary.r, sp.p.primary.g, sp.p.primary.b, 0.55) }
    }

    PageScroll {
        anchors.fill: parent


        // ---------- live sample: a little screen with the pop-up where it will be ----------
        Rectangle {
            id: stage
            width: parent.width
            height: 210
            radius: M3.sq ? 0 : (M3.rXL)
            clip: true
            gradient: Gradient { GradientStop { position: 0; color: M3.stageTop } GradientStop { position: 1; color: M3.stageBottom } }
            Rectangle { x: 16; y: 10; width: parent.width - 32; height: 18; radius: M3.sq ? 0 : (9); color: Qt.rgba(0, 0, 0, 0.35) }
            Sample {
                width: Math.min(stage.width - 40, page.v("popup_width", 360))
                height: M3.liquid ? 54 + page.v("font_size", 14) * 3 : Math.max(116, 80 + page.v("font_size", 14) * 3)
                x: page.v("pos_x", "right") === "left" ? 20 : (page.v("pos_x", "right") === "center" ? (stage.width - width) / 2 : stage.width - width - 20)
                y: page.v("pos_y", "top") === "top" ? 40 : stage.height - height - 16
                Behavior on x { NumberAnimation { duration: M3.d(480); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }
                Behavior on y { NumberAnimation { duration: M3.d(480); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }
                Behavior on width { NumberAnimation { duration: M3.d(360); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }
            }
        }
        Flow {
            width: parent.width
            visible: inShell
            spacing: 10
            Btn {
                objectName: "testNotification"
                primary: true
                sym: "send"
                text: I18n.t("Send a test")
                onClicked: page.ctl.sendTest()
            }
            Btn { sym: "right_panel_open"; text: I18n.t("Open control center"); onClicked: ShellConfig.runAction("notifications") }
        }

        // ---------- pop-ups ----------
        SectionTitle { text: I18n.t("Pop-ups"); sub: I18n.t("Where they appear and how long they stay. Pointing at one keeps it.") }
        ToggleRow {
            label: I18n.t("Silence Windows banners")
            desc: I18n.t("Use Windows Do not disturb. Keep priority alerts.")
            checked: page.v("quiet_windows", true)
            dflt: true
            onToggled: v => page.setv("quiet_windows", v)
        }
        SegRow {
            label: I18n.t("Side"); desc: I18n.t("Of the screen")
            options: [{ label: I18n.t("Left"), value: "left" }, { label: I18n.t("Middle"), value: "center" }, { label: I18n.t("Right"), value: "right" }]
            dflt: "right"; current: page.v("pos_x", "right")
            onChosen: function(x) { page.setv("pos_x", x) }
        }
        SegRow {
            label: I18n.t("Edge"); desc: I18n.t("Top or bottom")
            options: [{ label: I18n.t("Top"), value: "top" }, { label: I18n.t("Bottom"), value: "bottom" }]
            dflt: "top"; current: page.v("pos_y", "top")
            onChosen: function(x) { page.setv("pos_y", x) }
        }
        SliderRow {
            label: I18n.t("Width"); desc: I18n.t("How wide a pop-up is")
            from: 300; to: 520; step: 10; unit: " px"
            dflt: 360; value: page.v("popup_width", 360)
            onCommitted: function(x) { page.setv("popup_width", Math.round(x)) }
        }
        SliderRow {
            label: I18n.t("Time on screen"); desc: I18n.t("Seconds before a pop-up goes (a thin line shows what is left)")
            from: 2; to: 30; step: 1; unit: " s"
            dflt: 6; value: page.v("timeout", 6)
            onCommitted: function(x) { page.setv("timeout", Math.round(x)) }
        }

        // ---------- the look ----------
        SectionTitle { text: I18n.t("Theme"); sub: M3.golden ? I18n.t("Notifications and Control Center follow the shell appearance.") : I18n.t("For the pop-ups and the control center.") }
        Btn {
            sym: "auto_awesome"
            text: M3.glassChosen ? (M3.golden ? "Golden Gate" : "Liquid Glass") + "  ·  " + I18n.t("Themes") : I18n.t("Shell themes")
            onClicked: page.ctl.navigate("themes")
        }
        Grid {
            id: tgrid
            visible: !M3.golden
            width: parent.width
            columns: width > 700 ? 3 : 2
            spacing: 10
            Repeater {
                model: page.themes
                delegate: Rectangle {
                    id: tt
                    readonly property bool on: page.v("colors", "shell") === modelData.k
                    width: (tgrid.width - (tgrid.columns - 1) * 10) / tgrid.columns
                    height: 132
                    radius: M3.sq ? 0 : (tm.pressed ? M3.rM : M3.rL)
                    color: on ? M3.secondaryContainer : (tm.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                    border.width: on ? 2 : 0; border.color: M3.primary
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Behavior on radius { NumberAnimation { duration: M3.d(220) } }
                    Rectangle {
                        x: 10; y: 10; width: parent.width - 20; height: 74; radius: M3.sq ? 0 : (M3.rM)
                        gradient: Gradient { GradientStop { position: 0; color: M3.stageTop } GradientStop { position: 1; color: M3.stageBottom } }
                        Sample { small: true; p: page.pal(modelData.k, 0.92); x: 8; y: 8; width: parent.width - 16; height: 58 }
                    }
                    T { x: 14; y: 92; text: modelData.n; font.pixelSize: 13; font.weight: Font.Medium; color: tt.on ? M3.inkSecondaryC : M3.ink }
                    T { x: 14; y: 110; text: modelData.d; font.pixelSize: 11; color: M3.inkDim; width: parent.width - 28; elide: Text.ElideRight }
                    Rectangle { visible: tt.on; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 16; width: 22; height: 22; radius: M3.sq ? 0 : (11); color: M3.primary
                        Icon { anchors.centerIn: parent; name: "check"; glyph: ""; size: 13; color: M3.inkPrimary } }
                    MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.setv("colors", modelData.k) }
                }
            }
        }
        SliderRow {
            label: I18n.t("Text size"); desc: I18n.t("Of the pop-ups and the notifications in the control center")
            from: 10; to: 18; step: 1; unit: " px"
            dflt: 14; value: page.v("font_size", 14)
            onCommitted: function(x) { page.setv("font_size", Math.round(x)) }
        }
        SliderRow {
            label: I18n.t("Corners"); desc: I18n.t("How round the pop-ups are")
            from: 4; to: 32; step: 1; unit: " px"
            dflt: 22; value: page.v("radius", 22)
            onCommitted: function(x) { page.setv("radius", Math.round(x)) }
        }

        // ---------- transparency and blur ----------
        SectionTitle { text: I18n.t("Transparency") }
        SliderRow {
            label: I18n.t("Pop-ups"); desc: I18n.t("Lower is more see-through")
            from: 0.84; to: 1; step: 0.02; decimals: 2
            dflt: 0.94; value: page.v("popup_opacity", 0.94)
            onCommitted: function(x) { page.setv("popup_opacity", x.toFixed(2)) }
        }
        SliderRow {
            label: I18n.t(M3.glassChosen && !M3.golden ? "History and audio panels" : "Control center")
            desc: I18n.t("Lower is more see-through")
            from: 0.84; to: 1; step: 0.02; decimals: 2
            dflt: 0.90; value: page.v("opacity", 0.90)
            onCommitted: function(x) { page.setv("opacity", x.toFixed(2)) }
        }

        Btn {
            visible: M3.glassChosen
            sym: "tune"
            text: I18n.t("Control center") + " · " + I18n.t("Glass opacity")
            onClicked: page.ctl.navigate("themes")
        }

        // ---------- the sound (V5.02: here too, with its volume) ----------
        SectionTitle { text: I18n.t("Sound"); sym: "notifications_active"; sub: I18n.t("For new notifications. Click one to hear it.") }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: ["glass", "droplet", "chime", "bubble", "marimba", "aurora", "ping", "harp", "keys", "ripple", "off"]
                delegate: Rectangle {
                    readonly property bool on: page.v("sound", "glass") === modelData
                    width: sl.implicitWidth + 30; height: 36; radius: M3.sq ? 0 : (on ? 18 : 10)
                    color: on ? M3.secondaryContainer : (sdm.containsMouse ? M3.surfaceHigh : M3.surfaceC)
                    border.width: on ? 0 : 1; border.color: M3.outlineVariant
                    Behavior on radius { NumberAnimation { duration: M3.d(200) } }
                    T { id: sl; anchors.centerIn: parent; font.pixelSize: 13; font.weight: Font.Medium; color: parent.on ? M3.inkSecondaryC : M3.ink
                        text: modelData === "off" ? I18n.t("Off") : I18n.t(modelData.charAt(0).toUpperCase() + modelData.slice(1)) }
                    MouseArea { id: sdm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (modelData !== "off") page.hear(modelData, page.v("sound_volume", 45)); page.setv("sound", modelData) } }
                }
            }
        }
        SliderRow {
            visible: page.v("sound", "glass") !== "off"
            label: I18n.t("Notification sound volume")
            desc: I18n.t("How loud the notification sound is, on top of your system volume")
            from: 0; to: 100; step: 5; unit: " %"
            dflt: 45; value: page.v("sound_volume", 45)
            onCommitted: function(x) { page.setv("sound_volume", Math.round(x)); page.hear(page.v("sound", "glass"), Math.round(x)) }
        }
    }
}
