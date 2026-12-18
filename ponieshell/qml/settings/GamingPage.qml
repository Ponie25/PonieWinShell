import QtQuick

// rice-settings/GamingPage.qml @ f311fd2
Item {
    id: page
    readonly property var ctl: Window.window
    readonly property var fx: SettingsBackend
    function fxOpt(k) { return SettingsBackend.effectsConfig[k] === true }
    function setOpt(k,v) { SettingsBackend.save("effects",k,JSON.stringify(v)) }
    function setGaming(value) { SettingsBackend.gaming = value }
    PageScroll {
        anchors.fill: parent

        // ---------- the big switch ----------
        Rectangle {
            id: hero
            width: parent.width
            height: 156
            radius: M3.sq ? 0 : (M3.rXL)
            color: page.fx.gaming ? M3.primaryContainer : M3.surfaceC
            Behavior on color { ColorAnimation { duration: M3.d(600) } }
            clip: true
            // a soft shape in the corner that turns when gaming mode switches
            Rectangle {
                width: 200; height: 200; radius: M3.sq ? 0 : (64)
                x: parent.width - 270; y: -70
                rotation: page.fx.gaming ? 45 : 20
                color: page.fx.gaming ? M3.alpha(M3.primary, 0.22) : M3.alpha(M3.ink, 0.04)
                Behavior on rotation { NumberAnimation { duration: M3.d(1400); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0, 0, 1, 1, 1] } }
                Behavior on color { ColorAnimation { duration: M3.d(600) } }
            }
            Rectangle {
                x: 24; anchors.verticalCenter: parent.verticalCenter
                width: 72; height: 72; radius: M3.sq ? 0 : (page.fx.gaming ? 24 : 36)
                color: page.fx.gaming ? M3.primary : M3.surfaceHighest
                Behavior on radius { NumberAnimation { duration: M3.d(700); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1, 1, 1] } }
                Behavior on color { ColorAnimation { duration: M3.d(500) } }
                T { kind: "icon"; anchors.centerIn: parent; text: ""; font.pixelSize: 30; color: page.fx.gaming ? M3.inkPrimary : M3.ink }
            }
            Column {
                x: 116; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 116 - 100
                spacing: 4
                T { kind: "title"; text: page.fx.gaming ? I18n.t("Game on") : I18n.t("Gaming mode"); font.pixelSize: 24; font.weight: Font.Medium
                    color: page.fx.gaming ? M3.inkPrimaryC : M3.ink }
                T { kind: "reading"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 12
                    color: page.fx.gaming ? M3.inkPrimaryC : M3.inkDim
                    text: page.fx.gaming ? I18n.t("Effects you did not keep below are off, so games get the speed.") : I18n.t("Reduce shell animations, transparency and shadows while playing.") }
            }
            Tog { anchors.right: parent.right; anchors.rightMargin: 26; anchors.verticalCenter: parent.verticalCenter
                checked: page.fx.gaming === true; onToggled: function(v) { page.setGaming(v) } }
        }

        // the game bar
        Rectangle {
            width: parent.width; height: 84; radius: M3.sq ? 0 : (M3.rL); color: M3.surfaceC
            Rectangle { x: 18; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: M3.sq ? 0 : (16); color: M3.secondaryContainer
                Icon { anchors.centerIn: parent; name: "space_dashboard"; glyph: "\uf009"; size: 22; color: M3.inkSecondaryC } }
            Column {
                x: 80; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 80 - 170; spacing: 3
                T { text: I18n.t("Game bar  ·  Win + G"); font.pixelSize: 14; font.weight: Font.Medium }
                T { kind: "reading"; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12; color: M3.inkDim
                    text: I18n.t("CPU, GPU, RAM, screenshots, recording, microphone and volume per app") }
            }
            Btn { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("Open"); sym: "open_in_new"; icon: ""; primary: true
                onClicked: SettingsBackend.runAction("gaming") }
        }

        // the gaming workspace (it lives with the window rules)
        Rectangle {
            width: parent.width; height: 84; radius: M3.sq ? 0 : (M3.rL); color: M3.surfaceC
            Rectangle { x: 18; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: M3.sq ? 0 : (16); color: M3.tertiaryContainer
                Icon { anchors.centerIn: parent; name: "view_carousel"; glyph: "\uf2d2"; size: 22; color: M3.inkTertiaryC } }
            Column {
                x: 80; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 80 - 170; spacing: 3
                T { text: I18n.t("Gaming workspace"); font.pixelSize: 14; font.weight: Font.Medium }
                T { kind: "reading"; width: parent.width; elide: Text.ElideRight; font.pixelSize: 12; color: M3.inkDim
                    text: I18n.t("Games open on their own workspace, apart from your windows") }
            }
            Btn { anchors.right: parent.right; anchors.rightMargin: 18; anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("Set up"); sym: "arrow_forward"; icon: ""
                onClicked: page.ctl.page = 36 }
        }

        SectionTitle { text: I18n.t("While you play"); sub: I18n.t("What stays on in gaming mode.") }
        ToggleRow { label: I18n.t("Keep blur & transparency"); desc: I18n.t("Off: everything is solid while you play (faster)"); checked: page.fxOpt("keep_blur"); onToggled: function(v) { page.setOpt("keep_blur", v) } }
        ToggleRow { label: I18n.t("Keep animations"); desc: I18n.t("Shell panels still animate"); checked: page.fxOpt("keep_anim"); onToggled: function(v) { page.setOpt("keep_anim", v) } }
        ToggleRow { label: I18n.t("Keep shadows"); desc: I18n.t("Shadows under shell panels"); checked: page.fxOpt("keep_shadows"); onToggled: function(v) { page.setOpt("keep_shadows", v) } }
        ToggleRow { label: I18n.t("Do Not Disturb"); desc: I18n.t("No notification popups while gaming mode is on"); checked: page.fxOpt("dnd"); onToggled: function(v) { page.setOpt("dnd", v) } }
        Btn { text: I18n.t("Recorder"); sym: "videocam"; onClicked: page.ctl.page = 5 }
    }
}
