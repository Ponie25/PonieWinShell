import QtQuick
import QtQuick.Dialogs

// WallpaperPage.qml and WallPicker.qml @ f311fd2. Still pictures supported by Windows.
Item {
    id: page
    readonly property var ctl: Window.window
    readonly property var backend: ShellConfig.wallpapers
    property var w: ({ dir: "", current: "", walls: [], dirs: [], slideshow: {} })
    readonly property var st: w
    function walls(args, msg) {
        const ok = backend.command(args)
        if (!ok || (args[0] !== "set" && args[0] !== "next"))
            ctl.status = ok ? msg : I18n.t("That did not work")
    }
    function home(p) { return w.home ? (p || "").replace(w.home, "~") : p }
    function setWall(p) { walls(["set", p], "") }
    Connections {
        target: page.backend
        function onChanged() { if (page.visible) page.backend.refresh() }
        function onListed(result) { page.w = result }
        function onApplied(ok) { page.ctl.status = ok ? I18n.t("Wallpaper set") : I18n.t("That did not work") }
    }
    onVisibleChanged: if (visible) backend.refresh()
    Component.onCompleted: if (visible) backend.refresh()
    FolderDialog {
        id: pick
        title: I18n.t("Wallpaper folder")
        onAccepted: page.walls(["folder", "add", selectedFolder], I18n.t("Folder added"))
    }
    function randomWall() { const l = (w.walls || []).filter(function(x) { return !x.live }); if (l.length) setWall(l[Math.floor(Math.random() * l.length)].path) }
    PageScroll {
        anchors.fill: parent

        // ---------- what you have now ----------
        Rectangle {
            id: now
            width: parent.width
            height: Math.max(230, Math.min(300, width * 0.32))
            radius: M3.sq ? 0 : (M3.rXL)
            color: M3.surfaceC
            Rectangle {
                id: frame
                x: 12; y: 12
                width: Math.min(parent.width * 0.56, (parent.height - 24) * 16 / 9)
                height: parent.height - 24
                radius: M3.sq ? 0 : (M3.rL)
                color: M3.surfaceHigh
                RoundImage {
                    anchors.fill: parent
                    cornerRadius: M3.rL
                    fallback: ""
                    res: 1280
                    source: page.w.currentUrl || ""
                }
                Rectangle {
                    anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 10
                    width: nt.implicitWidth + 20; height: 26; radius: M3.sq ? 0 : (13)
                    color: Qt.rgba(0, 0, 0, 0.55)
                    visible: page.w.current !== ""
                    T { id: nt; anchors.centerIn: parent; text: (page.w.current || "").split("/").pop(); font.pixelSize: 11; color: "#ffffff"
                        width: Math.min(implicitWidth, frame.width - 40); elide: Text.ElideMiddle }
                }
            }
            Column {
                x: frame.x + frame.width + 20
                y: 18
                width: parent.width - x - 18
                spacing: 10
                T { text: I18n.t("Theme"); font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.1; color: M3.primary }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: [M3.primary, M3.tertiary, M3.primaryContainer, M3.secondaryContainer, M3.surfaceHighest, M3.surfaceHigh, M3.surfaceC, M3.inkPrimaryC]
                        delegate: Rectangle { width: 30; height: 30; radius: M3.sq ? 0 : (15); color: modelData; border.width: 1; border.color: M3.alpha("#ffffff", 0.08) }
                    }
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Btn { text: I18n.t("Surprise me"); sym: "shuffle"; icon: ""; primary: true; enabled: page.st.manage !== false && page.w.walls.length > 0; onClicked: page.randomWall() }
                    Btn { text: I18n.t("Folder"); sym: "folder_open"; icon: ""; enabled: page.w.dirs.length > 0; onClicked: Qt.openUrlExternally(page.w.dirs[0].url) }
                }
            }
        }
        ToggleRow {
            label: I18n.t("Wallpapers from the shell")
            desc: I18n.t("Use your own wallpaper tool, or choose pictures here.")
            checked: page.st.manage !== false
            onToggled: function(v) {
                page.walls(["manage", v ? "on" : "off"], v ? I18n.t("Wallpapers on") : I18n.t("Wallpapers off")) }
        }
        ToggleRow {
            visible: page.backend.pickerEnabled !== undefined
            enabled: page.st.manage !== false
            opacity: enabled ? 1 : 0.5
            label: I18n.t("Wallpaper picker")
            desc: I18n.t("Win + W")
            checked: page.st.picker !== false && page.st.manage !== false
            onToggled: function(v) { page.walls(["picker", v ? "on" : "off"], I18n.t("Saved")) }
        }
        // ---------- all wallpapers ----------
        SectionTitle {
            text: I18n.t("Your wallpapers")
            sub: page.w.dir ? (page.w.walls.length + " " + I18n.t("in") + " " + ((page.w.dirs || []).length > 1 ? (page.w.dirs.length + " " + I18n.t("folders")) : page.home(page.w.dir)) + ". " + I18n.t("Click one to use it.")) : I18n.t("No wallpaper folder found (~/Pictures/Wallpapers).")
        }
        Field {
            id: search
            width: parent.width
            placeholder: I18n.t("Search wallpapers")
            onTextChanged: grid.sel = 0
            onKeyPressed: function(e) {
                const k = e.key
                if (k === Qt.Key_Escape) text = ""
                else if (k === Qt.Key_Right || k === Qt.Key_Down) grid.go(grid.sel + 1)
                else if (k === Qt.Key_Left || k === Qt.Key_Up) grid.go(grid.sel - 1)
                else if (k === Qt.Key_Home && text === "") grid.go(0)
                else if (k === Qt.Key_End && text === "") grid.go(grid.shown.length - 1)
                else return
                e.accepted = true
            }
            onAccepted: if (grid.shown[grid.sel] && page.st.manage !== false) page.setWall(grid.shown[grid.sel].path)
        }
        Grid {
            id: grid
            width: parent.width
            columns: width > 760 ? 4 : 3
            spacing: 10
            enabled: page.st.manage !== false
            property int sel: 0
            readonly property var shown: page.w.walls.filter(w => w.name.toLowerCase().indexOf(search.text.toLowerCase()) >= 0)
            function go(i) { sel = Math.max(0, Math.min(shown.length - 1, i)) }
            Repeater {
                model: grid.shown
                delegate: Item {
                    id: wt
                    readonly property bool on: search.editing ? grid.sel === index : page.w.current === modelData.path
                    width: (grid.width - (grid.columns - 1) * 10) / grid.columns
                    height: width * 0.62
                    Rectangle {
                        anchors.fill: parent
                        radius: M3.sq ? 0 : (wm.pressed ? M3.rS : M3.rL)
                        color: M3.surfaceHigh
                        border.width: wt.on ? 3 : 0
                        border.color: M3.primary
                        Behavior on radius { NumberAnimation { duration: M3.d(180) } }
                    }
                    RoundImage {
                        anchors.fill: parent
                        anchors.margins: wt.on ? 6 : 0
                        cornerRadius: wt.on ? M3.rM : M3.rL
                        res: 480
                        fallback: ""
                        source: modelData.url
                        scale: wm.containsMouse && !wt.on ? 1.03 : 1
                        Behavior on scale { NumberAnimation { duration: M3.d(220); easing.type: Easing.OutCubic } }
                        Behavior on anchors.margins { NumberAnimation { duration: M3.d(220); easing.type: M3.springy; easing.overshoot: 1.6 * Prefs.bounce } }
                    }
                    Rectangle {
                        visible: wt.on
                        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12
                        width: 26; height: 26; radius: M3.sq ? 0 : (13); color: M3.primary
                        Icon { anchors.centerIn: parent; name: "check"; glyph: ""; size: 15; color: M3.inkPrimary }
                    }
                    MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.setWall(modelData.path) }
                }
            }
        }
        SectionTitle { text: I18n.t("Slideshow"); visible: inShell && page.st.manage !== false }
        ToggleRow {
            visible: inShell && page.st.manage !== false
            label: I18n.t("Change the wallpaper by itself")
            desc: page.st.slideshow.on ? I18n.t("On: the next one comes in the time you chose below") : I18n.t("Off: the wallpaper stays until you pick another one")
            checked: page.st.slideshow.on === true
            onToggled: function(v) { page.walls(["slideshow", v ? "on" : "off"], v ? I18n.t("Slideshow on") : I18n.t("Slideshow off")) }
        }
        SegRow {
            visible: inShell && page.st.manage !== false && page.st.slideshow.on === true
            label: I18n.t("Every")
            options: [{ label: I18n.t("5 min"), value: "5" }, { label: I18n.t("15 min"), value: "15" }, { label: I18n.t("30 min"), value: "30" }, { label: "1 h", value: "60" }, { label: "3 h", value: "180" }]
            current: String(page.st.slideshow.minutes)
            onChosen: function(v) { page.walls(["slideshow", "minutes", v], I18n.t("Saved")) }
        }
        SegRow {
            visible: inShell && page.st.manage !== false && page.st.slideshow.on === true
            label: I18n.t("Order")
            options: [{ label: I18n.t("Shuffle"), value: "shuffle" }, { label: I18n.t("By name"), value: "name" }]
            current: page.st.slideshow.order || "shuffle"
            onChosen: function(v) { page.walls(["slideshow", "order", v], I18n.t("Saved")) }
        }
        SettingRow {
            visible: inShell && page.st.manage !== false && page.st.slideshow.on === true && page.st.dirs.length > 1
            label: I18n.t("From")
            desc: page.st.slideshow.folder ? page.home(page.st.slideshow.folder) : I18n.t("All your folders")
            reserved: 200
            Btn { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("Change"); sym: "folder"; icon: ""
                onClicked: {
                    // all folders, then each folder in turn
                    const l = [""].concat(page.st.dirs.map(function(d) { return d.path }))
                    const i = l.indexOf(page.st.slideshow.folder || "")
                    const nx = l[(i + 1) % l.length]
                    page.walls(["slideshow", "folder", nx], I18n.t("Saved"))
                } }
        }
        SettingRow {
            visible: inShell && page.st.manage !== false && page.st.slideshow.on === true
            label: I18n.t("Next wallpaper")
            desc: I18n.t("Skip to the next one now")
            reserved: 160
            Btn { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("Next"); sym: "skip_next"; icon: ""; primary: true
                onClicked: { page.walls(["next"], I18n.t("Next wallpaper")) } }
        }
        SectionTitle { text: I18n.t("Wallpaper folders"); sub: I18n.t("Pictures in these folders and one level below them.") }
        Repeater {
            model: page.st.dirs || []
            delegate: SettingRow {
                label: page.home(modelData.path)
                desc: modelData.from === "waypaper" ? I18n.t("From Waypaper") : (modelData.from === "default" ? I18n.t("The default folder") : I18n.t("Added by you"))
                reserved: 230
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Btn { text: I18n.t("Open"); sym: "folder_open"; icon: ""; variant: "text"; onClicked: Qt.openUrlExternally(modelData.url) }
                    Btn { visible: modelData.from === "yours"; text: I18n.t("Remove"); sym: "close"; icon: ""
                        onClicked: page.walls(["folder", "remove", modelData.path], I18n.t("Folder removed")) }
                }
            }
        }
        SettingRow {
            label: I18n.t("Add a folder")
            desc: I18n.t("Type its path and press Enter, or choose it")
            reserved: 430
            Row {
                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Field { id: addF; width: 270; placeholder: "~/Pictures/Walls"
                    onAccepted: { const d = text.trim(); if (d) { page.walls(["folder", "add", d], I18n.t("Folder added")); text = "" } } }
                Btn { text: I18n.t("Choose"); sym: "create_new_folder"; icon: ""
                    onClicked: pick.open() }
            }
        }
    }
}
