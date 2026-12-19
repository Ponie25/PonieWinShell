import QtQuick

Item {
    id: page
    readonly property var ctl: Window.window
    property var cs: SettingsBackend.cursorState()
    Connections {
        target: SettingsBackend
        function onChanged(section) {
            if (section === "cursor") page.cs = SettingsBackend.cursorState()
        }
    }
    property string pick: ""          // theme shown in the preview (hovered or current)

    readonly property var current: {
        const id = pick.length > 0 ? pick : (cs.theme || cs.defaultTheme)
        const l = cs.themes || []
        for (let i = 0; i < l.length; i++) if (l[i].id === id) return l[i]
        return l.length > 0 ? l[0] : null
    }
    function img(t, role) { return t && t.preview && t.preview[role] ? Qt.resolvedUrl(t.preview[role]) : "" }
    function apply(id) {
        if (SettingsBackend.applyCursor(id, cs.size))
            ctl.status = I18n.t("Cursor: ") + id.replace(/-/g, " ")
    }

    PageScroll {
        anchors.fill: parent

        // ---------- preview ----------
        Rectangle {
            visible: Prefs.previews
            width: parent.width
            height: 210
            radius: M3.sq ? 0 : (M3.rL)
            clip: true
            border.width: 0
            border.color: M3.outlineVariant
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: M3.stageTop }
                GradientStop { position: 1; color: M3.stageBottom }
            }
            T {
                x: 22; y: 18
                text: I18n.t("Preview")
                font.pixelSize: 12
                color: M3.inkDim
            }
            T {
                x: 22; y: 36
                text: page.current ? page.current.name : I18n.t("No cursor themes found")
                font.pixelSize: 20
                font.bold: true
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 26
                spacing: 34
                Repeater {
                    model: [{ r: "default", n: "Normal" }, { r: "pointer", n: "Link" }, { r: "text", n: "Text" },
                            { r: "wait", n: "Busy" }, { r: "grab", n: "Move" }]
                    delegate: Column {
                        spacing: 10
                        Item {
                            width: 64; height: 64
                            anchors.horizontalCenter: parent.horizontalCenter
                            Rectangle { anchors.fill: parent; radius: M3.sq ? 0 : (16); color: Qt.rgba(1, 1, 1, 0.05) }
                            Image {
                                anchors.centerIn: parent
                                width: Math.min(56, page.cs.size * 1.4); height: width
                                source: page.img(page.current, modelData.r)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                cache: false
                            }
                        }
                        T { anchors.horizontalCenter: parent.horizontalCenter; text: I18n.t(modelData.n); font.pixelSize: 11; color: M3.inkDim }
                    }
                }
            }
        }

        SectionTitle { text: I18n.t("Size") }
        SliderRow {
            label: I18n.t("Cursor size")
            desc: I18n.t("24 is normal, bigger is easier to see")
            from: 16; to: 64; step: 2; unit: " px"
            value: page.cs.size || 24
            onCommitted: function(x) {
                if (SettingsBackend.applyCursor(page.cs.theme || page.cs.defaultTheme, Math.round(x)))
                    page.ctl.status = I18n.t("Cursor size ") + Math.round(x)
            }
        }

        SectionTitle { text: I18n.t("Themes"); sub: I18n.t("Hover to preview, click to use. Applies to Windows system cursors.") }
        Flow {
            id: grid
            width: parent.width
            spacing: 10
            Repeater {
                model: page.cs.themes || []
                delegate: Rectangle {
                    readonly property bool on: page.cs.theme === modelData.id
                    width: (grid.width - 20) / 3
                    height: 92
                    radius: M3.sq ? 0 : (14)
                    color: tm.containsMouse ? M3.surfaceHigh : M3.surfaceC
                    border.width: on ? 2 : 1
                    border.color: on ? M3.primary : (tm.containsMouse ? M3.outline : M3.surfaceHighest)
                    Behavior on border.color { ColorAnimation { duration: 140 } }
                    Row {
                        x: 14; y: 14
                        spacing: 10
                        Image { width: 26; height: 26; fillMode: Image.PreserveAspectFit; source: page.img(modelData, "default") }
                        Image { width: 26; height: 26; fillMode: Image.PreserveAspectFit; source: page.img(modelData, "pointer") }
                        Image { width: 26; height: 26; fillMode: Image.PreserveAspectFit; source: page.img(modelData, "text") }
                    }
                    T {
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 14
                        width: parent.width - 40
                        text: modelData.name
                        font.pixelSize: 12
                        font.bold: on
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        visible: on
                        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
                        width: 18; height: 18; radius: M3.sq ? 0 : (9)
                        color: "#F6F5F4"
                        T { anchors.centerIn: parent; text: "✓"; font.pixelSize: 11; font.bold: true; color: "#0d0d0d" }
                    }
                    MouseArea {
                        id: tm
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: page.pick = modelData.id
                        onExited: if (page.pick === modelData.id) page.pick = ""
                        onClicked: page.apply(modelData.id)
                    }
                }
            }
        }
        SectionTitle { text: I18n.t("Cursor packs") }
        Repeater {
            model: page.cs.packs || []
            delegate: Rectangle {
                width: parent ? parent.width : 400
                height: 64
                radius: M3.sq ? 0 : (14)
                color: M3.surfaceC
                border.width: 1
                border.color: M3.outlineVariant
                Column {
                    x: 18; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 18 - 170
                    spacing: 3
                    T { text: modelData.name; font.pixelSize: 14; font.bold: true; width: parent.width; elide: Text.ElideRight }
                    T { kind: "reading"; text: modelData.themes.join(", "); font.pixelSize: 11; color: M3.inkDim; width: parent.width; elide: Text.ElideRight }
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "check_circle"; glyph: ""; size: 16; color: M3.primary }
                    T { anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Installed"); font.pixelSize: 13; font.weight: Font.Medium; color: M3.primary }
                }
            }
        }
    }
}
