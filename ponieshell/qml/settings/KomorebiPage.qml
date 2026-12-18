import QtQuick

// HyprlandPage.qml niriKeys and rice-niri gap conversion @ f311fd2.
Item {
    id: page
    readonly property var live: SettingsBackend.layoutInfo || ({})
    readonly property var config: SettingsBackend.tools
    readonly property int inner: config.gaps?.inner ?? live.inner ?? 5
    readonly property int outer: config.gaps?.outer ?? live.outer ?? 5
    function save(k, v) { SettingsBackend.saveTool(k, JSON.stringify(v)) }
    Component.onCompleted: SettingsBackend.refreshLayout()
    PageScroll {
        anchors.fill: parent
        SectionTitle { text: "Komorebi"; sub: SettingsBackend.toolError || (page.live.offline ? I18n.t("Komorebi did not respond") : I18n.t("Changes apply to all workspaces.")) }
        Btn { text: I18n.t("Refresh"); sym: "refresh"; onClicked: SettingsBackend.refreshLayout() }
        Column {
            width: parent.width
            visible: page.live.inner !== undefined && !page.live.offline
            spacing: 12
            SectionTitle { text: I18n.t("Gaps") }
            SliderRow {
                label: I18n.t("Inner gaps"); desc: I18n.t("Per side") + " · " + 2 * page.inner + " px " + I18n.t("between windows")
                from: 0; to: 40; step: 1; unit: " px"; value: page.inner; dflt: 5
                onCommitted: v => page.save("gaps", {inner:v,outer:page.outer})
            }
            SliderRow {
                label: I18n.t("Outer gaps"); desc: I18n.t("Screen edge") + " · " + Math.max(2*page.inner,page.outer) + " px"
                from: 0; to: 80; step: 1; unit: " px"; value: page.outer; dflt: 5
                onCommitted: v => page.save("gaps", {inner:page.inner,outer:v})
            }
            SectionTitle { text: I18n.t("Borders") }
            SliderRow {
                label: I18n.t("Border size"); desc: I18n.t("Thickness of window borders")
                from: 0; to: 12; step: 1; unit: " px"; value: page.config.border ?? page.live.border ?? 2; dflt: 2
                onCommitted: v => page.save("border",v)
            }
            SliderRow {
                label: I18n.t("Inactive window opacity"); desc: I18n.t("Opacity of unfocused windows")
                from: 30; to: 100; step: 5; unit: "%"; value: page.config.opacity ?? page.live.opacity ?? 100; dflt: 100
                onCommitted: v => page.save("opacity",v)
            }
        }
    }
}
