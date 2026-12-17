import QtQuick

// Settings > Desktop > Look & Feel: fastfetch (the logo and the info a terminal shows), the shell your terminals
// start and the terminal the keys open (rice-look). The top shows your terminal with fastfetch in it, as it is.
Item {
    id: page
    readonly property var ctl: Window.window
    ProfileSection { id: cfg; name: "minimal" }
    readonly property var mn: cfg.data
    function setMin(args) {
        const m = Object.assign({}, mn)
        if (args[0] === "on" || args[0] === "off") m.on = args[0] === "on"
        else if (args[0] === "set") m[args[1]] = args[1] === "width" ? Number(args[2]) : (args[1] === "frame" ? args[2] : args[2] === "on")
        const key = args[0] === "set" ? args[1] : "on"
        if (cfg.set(key, m[key])) ctl.status = I18n.t("Applied")
    }
    PageScroll {
        anchors.fill: parent
        SectionTitle { text: I18n.t("Minimal mode"); sub: I18n.t("Square corners everywhere and plain window frames, like a classic floating window manager.") }
        ToggleRow {
            label: I18n.t("Minimal mode")
            desc: I18n.t("Square windows, bar, dock, panels, menus, widgets and apps, without shadows")
            sym: "crop_square"; lit: page.mn.on === true
            checked: page.mn.on === true
            onToggled: function(v) { page.setMin([v ? "on" : "off"]) }
        }
        SegRow {
            visible: page.mn.on === true
            label: I18n.t("Window frame")
            desc: page.mn.frame === "double" ? I18n.t("Your theme color with a dark line outside it")
                : (page.mn.frame === "single" ? I18n.t("Your theme color only") : I18n.t("One quiet line"))
            options: [{ label: I18n.t("Double"), value: "double" }, { label: I18n.t("Single"), value: "single" }, { label: I18n.t("Thin"), value: "thin" }]
            current: page.mn.frame || "double"
            onChosen: function(v) { page.setMin(["set", "frame", v]) }
        }
        ToggleRow {
            visible: page.mn.on === true
            label: I18n.t("Solid windows")
            desc: I18n.t("No transparency and no blur anywhere (the terminal too); the blur settings wait until it is off")
            checked: page.mn.solid === true
            onToggled: function(v) { page.setMin(["set", "solid", v ? "on" : "off"]) }
        }
        ToggleRow {
            visible: page.mn.on === true
            label: I18n.t("Flat bar")
            desc: I18n.t("A flat bar along the edge with numbered workspaces; your bar comes back when Minimal mode is off")
            checked: page.mn.bar !== false
            onToggled: function(v) { page.setMin(["set", "bar", v ? "on" : "off"]) }
        }
    }
}
