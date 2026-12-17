import QtQuick

// Settings > Sound & language > Language & region: the clock (24 or 12 hours), °C or °F, the first day of the
// week, and the language you prefer (rice-region).
Item {
    id: page
    readonly property var ctl: Window.window
    ProfileSection { id: region; name: "region" }
    ProfileSection { id: weather; name: "weather" }
    ProfileSection { id: lyrics; name: "lyrics" }
    readonly property var rg: Object.assign({clock: "24", units: "c", week: "mon"}, region.data)
    readonly property var on: ({ weather: weather.data, lyrics: lyrics.data })
    function runBin(args, message) {
        const ok = args[0] === "rice-weather" ? weather.set("place", args[2] ?? "") : lyrics.set("enabled", args[1] === "on")
        if (ok) ctl.status = message
    }
    function set(k, v) {
        if (!region.set(k, v)) return
        page.ctl.status = I18n.t("Saved")
    }
    property var now: new Date()
    Timer { interval: 1000; running: Prefs.animate && page.visible; repeat: true; onTriggered: page.now = new Date() }
    function two(n) { return n < 10 ? "0" + n : "" + n }
    readonly property string clockText: rg.clock === "12"
        ? ((now.getHours() + 11) % 12 + 1) + ":" + two(now.getMinutes()) + (now.getHours() < 12 ? " AM" : " PM")
        : two(now.getHours()) + ":" + two(now.getMinutes())

    PageScroll {
        anchors.fill: parent

        // ---------- the clock as you will see it ----------
        Rectangle {
            width: parent.width; height: 150; radius: M3.sq ? 0 : (M3.rXL); color: M3.primaryContainer
            clip: true
            Item {
                x: 24; anchors.verticalCenter: parent.verticalCenter
                width: 110; height: 110
                Blob { anchors.fill: parent; kind: Prefs.accentShape; color: M3.alpha(M3.primary, 0.3)
                    RotationAnimation on rotation { from: 0; to: 360; duration: 30000; loops: Animation.Infinite; running: Prefs.animate && page.visible } }
                Icon { anchors.centerIn: parent; name: "language"; glyph: ""; size: 40; color: M3.inkPrimaryC }
            }
            Column {
                x: 160; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                T { text: I18n.t("LANGUAGE & REGION"); font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2; color: M3.alpha(M3.inkPrimaryC, 0.75) }
                T { kind: "number"; text: page.clockText; font.pixelSize: 34; font.weight: Font.Medium; color: M3.inkPrimaryC }
                T { text: page.now.toLocaleDateString(I18n.loc, "dddd, d MMMM") + "  ·  " + (page.rg.units === "f" ? "41°F" : "5°C") + I18n.t(" outside (example)")
                    font.pixelSize: 12; color: M3.alpha(M3.inkPrimaryC, 0.85) }
            }
        }

        SectionTitle { text: I18n.t("Region"); sub: I18n.t("How times, temperatures and calendars look in the shell.") }
        SegRow {
            label: I18n.t("Clock format"); desc: I18n.t("The bar, the game bar and the desktop")
            options: [{ label: "24 h", value: "24" }, { label: "12 h", value: "12" }]
            current: page.rg.clock === "12" ? "12" : "24"
            onChosen: function(x) { page.set("clock", x) }
        }
        SegRow {
            label: I18n.t("Temperature"); desc: I18n.t("Weather widgets and the lock screen")
            options: [{ label: I18n.t("Celsius °C"), value: "c" }, { label: I18n.t("Fahrenheit °F"), value: "f" }]
            current: page.rg.units
            onChosen: function(x) { page.set("units", x) }
        }

        SectionTitle { text: I18n.t("Online lookups"); sub: I18n.t("What the shell asks other websites. Nothing goes out for one that is off.") }
        SettingRow {
            label: I18n.t("Weather place"); desc: page.on.weather && page.on.weather.place
                ? I18n.t("The weather widgets ask wttr.in about this place")
                : I18n.t("Off. Type a city to turn it on (without one, wttr.in would locate your IP)")
            reserved: 330
            Row {
                anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Field { id: placeField; text: weather.data.place ?? ""; width: 170; placeholder: I18n.t("e.g. Warsaw")
                    onAccepted: if (text.trim() !== "") page.runBin(["rice-weather", "place", text.trim()], I18n.t("Weather place saved")) }
                Btn { text: I18n.t("Save"); variant: "tonal"; anchors.verticalCenter: parent.verticalCenter
                    onClicked: if (placeField.text.trim() !== "") page.runBin(["rice-weather", "place", placeField.text.trim()], I18n.t("Weather place saved")) }
                Btn { visible: !!(page.on.weather && page.on.weather.place); text: I18n.t("Off"); variant: "text"; anchors.verticalCenter: parent.verticalCenter
                    onClicked: { placeField.text = ""; page.runBin(["rice-weather", "off"], I18n.t("Weather lookups off")) } }
            }
        }
        ToggleRow {
            label: I18n.t("Song lyrics"); desc: I18n.t("Asks lrclib.net for the lyrics of what you play (it learns the artist and the title). Lyrics already found keep working")
            checked: !!(page.on.lyrics && page.on.lyrics.enabled)
            onToggled: function(v) { page.runBin(["rice-lyrics", v ? "on" : "off"], v ? I18n.t("Lyrics lookups on") : I18n.t("Lyrics lookups off")) }
        }
        ToggleRow {
            visible: typeof SettingsBackend.watchUpdates === "function"
            label: I18n.t("Check for updates"); desc: I18n.t("Asks GitHub once a day whether a new version is out, and tells you")
            checked: visible && SettingsBackend.updateWatch
            onToggled: function(v) {
                if (SettingsBackend.watchUpdates(v))
                    page.ctl.status = I18n.t(v ? "Update checks on" : "Update checks off")
                else page.ctl.status = I18n.t("Could not save update settings")
            }
        }
    }
}
