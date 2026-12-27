import QtQuick
import LiquidGlass

Item {
    id: page
    readonly property var ctl: Window.window
    ProfileSection { id: cfg; name: "settings_app" }
    ProfileSection { id: notifications; name: "notify" }

    function apply(key, value) {
        if (cfg.set(key, value)) ctl.status = I18n.t("Applied")
    }

    component ThemeTile: Rectangle {
        id: tile
        required property bool golden
        readonly property bool glass: golden
        required property string label
        readonly property real reserved: 0 // Indexed by the Settings row search.
        required property string desc
        readonly property bool selected: glass === M3.glassChosen && golden === M3.golden
        objectName: golden ? "goldenTheme" : "classicTheme"
        width: (tiles.width - (tiles.columns - 1) * tiles.spacing) / tiles.columns
        height: details.y + details.implicitHeight + 16
        radius: M3.sq ? 0 : M3.rL
        color: M3.mac ? (hit.containsMouse ? M3.insetHover : M3.inset) : hit.containsMouse ? M3.surfaceHigh : M3.surfaceC
        border.color: selected || activeFocus ? M3.selection : M3.mac ? M3.hairline : M3.outlineVariant
        border.width: selected || activeFocus ? 2 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: label
        Accessible.checked: selected
        Accessible.onPressAction: choose()
        Keys.onSpacePressed: choose()
        Keys.onReturnPressed: choose()
        function choose() { page.apply("shellTheme", golden ? "golden" : "classic") }

        Item {
            id: miniature
            x: 10; y: 10
            width: parent.width - 20
            height: M3.mac ? 120 : 148
            Item {
                id: backdrop
                anchors.fill: parent
                RoundImage {
                    anchors.fill: parent
                    cornerRadius: M3.rM
                    source: M3.glassWall
                    res: 640
                    fallback: ""
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width - 24, symbols.implicitWidth + 40)
                height: 56
                radius: M3.sq ? 0 : height / 2
                color: previewGlass.painted ? "transparent" : M3.surface
                PanelGlass {
                    id: previewGlass
                    dark: !M3.lightGlass
                    clearTint: tile.golden && M3.liveChosen ? (liveLevel.dragging ? liveLevel.shown / 100 : M3.liveSolid)
                              : tile.golden ? (tintLevel.dragging ? tintLevel.shown / 100 : M3.glassTint) : -1
                    fineEdges: true
                    materialRole: "tile"
                    opacity: M3.liveChosen ? 1 : glassLevel.dragging ? glassLevel.shown / 100 : M3.glassOpacity
                    on: tile.glass && !M3.sq && !ShellConfig.effectsConfig.lite && !ShellConfig.gaming
                    scene: backdrop
                    reduce: M3.reduceGlass
                    textPanel: false
                }
                Row {
                    id: symbols
                    anchors.centerIn: parent
                    spacing: 16
                    Repeater {
                        model: ["apps", "folder", "music_note", "settings"]
                        Icon { required property string modelData; name: modelData; glyph: ""; size: 22; color: M3.ink }
                    }
                }
            }
        }
        Column {
            id: details
            x: 18; y: miniature.y + miniature.height + 12
            width: parent.width - x - 46
            spacing: 3
            T { width: parent.width; text: tile.label; color: M3.ink; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
            T { width: parent.width; text: tile.desc; color: M3.inkDim; font.pixelSize: 12; wrapMode: Text.WordWrap }
        }
        Rectangle {
            anchors.right: parent.right; anchors.rightMargin: 16
            y: details.y
            width: 22; height: width; radius: width / 2
            color: tile.selected ? M3.selection : "transparent"
            border.color: tile.selected ? M3.selection : M3.outline
            Icon { visible: tile.selected; anchors.centerIn: parent; name: "check"; glyph: ""; size: 16; color: M3.selectionInk }
        }
        MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.choose() }
    }

    PageScroll {
        anchors.fill: parent
        SectionTitle { text: I18n.t("Shell theme"); sub: I18n.t("Choose a look for the entire shell."); sym: "palette"; topPadding: 6 }
        Grid {
            id: tiles
            width: parent.width
            columns: width >= 480 ? 2 : 1
            spacing: 12
            ThemeTile { golden: false; label: "DarkShadow"; desc: I18n.t("Solid tonal surfaces") }
            ThemeTile { golden: true; label: "Golden Gate"; desc: I18n.t("Clear glass and spring motion") }
        }
        SegRow {
            objectName: "shellAppearance"
            visible: M3.golden
            label: I18n.t("Appearance")
            desc: I18n.t("Auto follows the Windows app mode across the shell.")
            options: [
                { label: I18n.t("Light"), value: "light" },
                { label: I18n.t("Dark"), value: "dark" },
                { label: I18n.t("Auto"), value: "auto" }
            ]
            current: page.ctl.colorMode
            dflt: "auto"
            onChosen: value => page.ctl.setColorMode(value)
        }
        T {
            width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 13; color: M3.inkDim
            visible: text.length > 0
            text: !M3.glassChosen ? "" : !M3.liquid ? I18n.t("Glass pauses in Minimal, Lite or Gaming mode.")
                : GraphicsInfo.api === GraphicsInfo.Software ? I18n.t("This renderer uses the solid fallback.")
                : !M3.liveGlass && !M3.glassWall.toString() ? I18n.t("Choose a wallpaper to see refraction.") : ""
        }
        ToggleRow {
            objectName: "liveGlass"
            visible: M3.golden
            enabled: M3.liquid && !M3.reduceGlass
            label: "Live Glass · RustyMacOS"
            desc: M3.liveGlass && !page.ctl.liveReady
                ? I18n.t("Waiting for a live frame. Using the standard backdrop for now.")
                : I18n.t("Refract the desktop on the GPU using Windows Graphics Capture.")
            checked: M3.liveChosen
            dflt: false
            onToggled: v => page.apply("liveGlass", v)
        }
        T {
            visible: M3.golden
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 13
            color: M3.inkDim
            text: I18n.t("Uses more video memory. Frames stay on this device and are never saved. The shell may be hidden from screenshots and screen sharing.")
        }
        SliderRow {
            id: liveLevel
            objectName: "liveSolid"
            visible: M3.liveChosen
            enabled: M3.liveGlass
            label: I18n.t("Glass solidity")
            desc: I18n.t("Clear at 0%, almost solid at 100%. RustyMacOS defaults to 50%.")
            from: 0; to: 100; step: 1; unit: "%"
            value: Math.round(M3.liveSolid * 100)
            dflt: 50
            onCommitted: v => page.apply("liveSolid", Math.round(v))
        }
        SliderRow {
            id: tintLevel
            objectName: "glassTint"
            visible: M3.golden && !M3.liveChosen
            enabled: M3.liquid && !M3.reduceGlass
            label: I18n.t("Glass tint")
            desc: I18n.t("Clear at 0%. Increase the tint for more contrast behind text.")
            from: 0; to: 100; step: 1; unit: "%"
            value: Math.round(M3.glassTint * 100)
            dflt: 0
            onCommitted: v => page.apply("glassTint", Math.round(v))
        }
        ToggleRow {
            objectName: "glassSprings"
            visible: M3.golden
            enabled: M3.liquid
            label: I18n.t("Spring animations")
            desc: I18n.t("Let panels and controls settle with a gentle bounce.")
            checked: M3.glassSprings
            dflt: true
            onToggled: v => page.apply("glassSprings", v)
        }
        SliderRow {
            id: glassLevel
            visible: M3.glassChosen && !M3.liveChosen
            enabled: M3.liquid && !M3.reduceGlass
            label: I18n.t("Glass opacity")
            desc: M3.golden ? I18n.t("Adjust the entire lens, including its rim and blur.") : I18n.t("Lower values reveal more of the windows behind the shell.")
            from: 0; to: 100; step: 1; unit: "%"
            value: Math.round(M3.glassOpacity * 100)
            dflt: M3.defaultGlassOpacity
            onCommitted: v => page.apply("glassOpacity", Math.round(v))
        }
        ToggleRow {
            objectName: "controlCenterBlur"
            visible: M3.glassChosen && !M3.liveChosen
            enabled: M3.liquid && !M3.reduceGlass
            label: I18n.t("Blur behind the control center")
            desc: I18n.t("On Windows 11, soften background details while keeping the colors visible.")
            checked: notifications.data.blur !== false
            dflt: true
            onToggled: v => {
                if (notifications.set("blur", v)) page.ctl.status = I18n.t("Applied")
            }
        }
        ToggleRow {
            visible: M3.glassChosen
            label: I18n.t("Reduce transparency")
            desc: I18n.t("Increase the frost behind text and controls.")
            checked: M3.reduceGlass; dflt: false
            onToggled: v => page.apply("reduceGlass", v)
        }
        SectionTitle { text: I18n.t("Notifications"); sym: "notifications"; topPadding: 10 }
        Flow {
            width: parent.width; spacing: 10
            Btn { primary: true; sym: "send"; text: I18n.t("Preview a notification"); onClicked: page.ctl.sendTest() }
            Btn { sym: "tune"; text: I18n.t("Notifications"); onClicked: page.ctl.navigate("notifications") }
        }
    }
}
