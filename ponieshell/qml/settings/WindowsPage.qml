import QtQuick
Item {
    id: page
    ProfileSection { id: shadows; name: "shadows" }
    readonly property var sh: shadows.data
    function setSh(k, v) {
        if (shadows.set(k, v)) Window.window.status = I18n.t("Shell shadows saved")
    }
    component Head: Row {
        property string icon: ""
        property string glyph: ""
        property string title: ""
        property string sub: ""
        spacing: 14
        topPadding: 16
        Item {
            width: 40; height: 40
            Blob { anchors.fill: parent; kind: Prefs.accentShape; color: M3.secondaryContainer }
            Icon { anchors.centerIn: parent; name: parent.parent.icon; glyph: parent.parent.glyph; size: 18; color: M3.inkSecondaryC }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            T { kind: "title"; text: parent.parent.title; font.pixelSize: 15; font.weight: Font.DemiBold; color: M3.primary; leftPadding: 6 }
            T { kind: "reading"; text: parent.parent.sub; font.pixelSize: 12; color: M3.inkDim }
        }
    }

    PageScroll {
        anchors.fill: parent
        // ---------- shell shadows ----------
        Head { icon: "layers"; glyph: ""; title: I18n.t("Shell shadows"); sub: I18n.t("Under the bar, panels and notifications") }
        ToggleRow { label: I18n.t("Enable shell shadows"); desc: I18n.t("All of the ones below"); checked: page.sh.enabled !== false; onToggled: function(v) { page.setSh("enabled", v) } }
        ToggleRow { label: I18n.t("Bar"); desc: I18n.t("Under the bar and its notch"); checked: page.sh.bar !== false; onToggled: function(v) { page.setSh("bar", v) } }
        ToggleRow { label: I18n.t("Panels and pop-ups"); desc: I18n.t("The control center and the menus of the bar"); checked: page.sh.panels !== false; onToggled: function(v) { page.setSh("panels", v) } }
        ToggleRow { label: I18n.t("Notifications"); desc: I18n.t("Under notification pop-ups"); checked: page.sh.notifications !== false; onToggled: function(v) { page.setSh("notifications", v) } }
        SliderRow {
            label: I18n.t("Thickness"); desc: I18n.t("How far shell shadows reach")
            from: 4; to: 40; step: 1; unit: " px"
            value: page.sh.size !== undefined ? page.sh.size : 18
            onCommitted: function(v) { page.setSh("size", Math.round(v)) }
        }
        SliderRow {
            label: I18n.t("Intensity"); desc: I18n.t("How dark shell shadows are")
            from: 0; to: 100; step: 5; unit: " %"
            value: page.sh.strength !== undefined ? page.sh.strength : 45
            onCommitted: function(v) { page.setSh("strength", Math.round(v)) }
        }
    }
}
