import QtQuick

// PonieShadowShell f311fd2, CarePage and rice-perf. Settings is part of this process.
Item {
    id: page
    readonly property var perf: SettingsBackend.careStats || ({})
    readonly property var fixes: ShellConfig.effectsConfig.lite ? [] : [{
        text: "Light mode: no blur, no see-through, no shadows. Best on laptops and older graphics.",
        label: "Light mode on", frees: 0
    }]
    function mb(b) { return b >= 1073741824 ? (b / 1073741824).toFixed(1) + " GB" : Math.max(0, Math.round(b / 1048576)) + " MB" }
    Timer { interval: 5000; repeat: true; triggeredOnStart: true
        running: page.visible && page.enabled && !!page.Window.window && page.Window.window.visible
        onTriggered: SettingsBackend.sampleCare() }
    PageScroll {
        anchors.fill: parent
        SectionTitle { text: I18n.t("Care"); sym: "health_and_safety"
            sub: I18n.t("PonieShell and Settings share one process.") }
        // ==================== what the shell uses ====================
        SectionTitle { text: I18n.t("What the shell uses"); sym: "memory"
            sub: I18n.t("Resident memory and CPU per logical core, refreshed every 5 seconds.") }
        Rectangle {
            width: parent.width
            height: useCol.height + 32
            radius: M3.sq ? 0 : M3.rL
            color: M3.surfaceC
            Column {
                id: useCol
                x: 20; y: 16
                width: parent.width - 40
                spacing: 10
                Row {
                    spacing: 10
                    T { text: page.mb(page.perf.total || 0); font.pixelSize: 30; font.weight: Font.DemiBold; color: M3.primary }
                    T { anchors.baseline: parent.children[0].baseline; text: I18n.t("in all"); font.pixelSize: 14; color: M3.inkDim }
                }
                Repeater {
                    model: (page.perf.rows || []).slice(0, 8)
                    delegate: Item {
                        id: ur
                        required property var modelData
                        width: useCol.width; height: 30
                        readonly property real most: Math.max(1, (page.perf.rows && page.perf.rows.length) ? page.perf.rows[0].mem : 1)
                        T { width: 190; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; font.pixelSize: 13
                            text: I18n.t(ur.modelData.name) + (ur.modelData.count > 1 ? "  ×" + ur.modelData.count : "") }
                        Rectangle {
                            x: 200; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 200 - 150; height: 10; radius: 5; color: M3.surfaceHigh
                            Rectangle {
                                width: Math.max(6, parent.width * ur.modelData.mem / ur.most); height: parent.height; radius: 5; color: M3.primary
                                Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                            }
                        }
                        T { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 13; color: M3.inkDim
                            text: page.mb(ur.modelData.mem) + "   " + ur.modelData.cpu.toFixed(1) + "%" }
                    }
                }
                T { visible: (page.perf.rows || []).length === 0; text: page.perf.error ? I18n.t("Measurement unavailable") : I18n.t("Measuring..."); color: M3.inkDim; font.pixelSize: 13 }
            }
        }
        // one click lighter
        Repeater {
            model: page.fixes
            delegate: Rectangle {
                id: fx
                required property var modelData
                width: parent.width
                height: Math.max(64, fxText.height + 28)
                radius: M3.sq ? 0 : M3.rM
                color: M3.surfaceC
                Icon { x: 18; anchors.verticalCenter: parent.verticalCenter; name: "bolt"; glyph: ""; size: 22; color: M3.primary }
                T {
                    id: fxText
                    x: 56; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 56 - fxBtn.width - 36
                    wrapMode: Text.WordWrap; font.pixelSize: 13
                    text: I18n.t(fx.modelData.text) + (fx.modelData.frees > 0 ? "  " + I18n.t("(frees about %1)", page.mb(fx.modelData.frees)) : "")
                }
                Btn {
                    id: fxBtn
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t(fx.modelData.label); enabled: !ShellConfig.effectsConfig.lite
                    onClicked: SettingsBackend.save("effects", "lite", "true")
                }
            }
        }
    }
}
