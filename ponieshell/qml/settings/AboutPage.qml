import QtQuick

// Settings > About: the version of DarkShadow's Shell, updates, this computer and what it is made with.
Item {
    id: page
    readonly property var info: SettingsBackend.systemInfo
    function open(url) { Qt.openUrlExternally(url) }

    PageScroll {
        anchors.fill: parent

        // ---------- who we are ----------
        Rectangle {
            width: parent.width
            height: 200
            radius: M3.sq ? 0 : (M3.rXL)
            color: M3.primaryContainer
            clip: true
            Rectangle { width: 220; height: 220; radius: M3.sq ? 0 : (110); x: parent.width - 280; y: -80; color: M3.alpha(M3.primary, 0.16) }
            Rectangle { width: 110; height: 110; radius: M3.sq ? 0 : (36); rotation: 18; x: parent.width - 170; y: 120; color: M3.alpha(M3.primary, 0.12) }
            MoonLogo { x: 18; anchors.verticalCenter: parent.verticalCenter; size: 190; running: page.visible && !Window.window.flat && !M3.sq }
            Column {
                x: 212; anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 212 - 24
                spacing: 6
                T { kind: "title"; text: I18n.t("DarkShadow's Shell"); font.pixelSize: 28; font.weight: Font.Medium; color: M3.inkPrimaryC }
                Row {
                    spacing: 8
                    Rectangle { width: vt.implicitWidth + 20; height: 26; radius: M3.sq ? 0 : (13); color: M3.primary
                        T { id: vt; anchors.centerIn: parent; text: "V" + (page.info.version || "?"); font.pixelSize: 12; font.bold: true; color: M3.inkPrimary } }
                }
                T { kind: "reading"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 12; color: M3.inkPrimaryC
                    text: I18n.t("PonieShell for Windows and Komorebi. Based on DarkShadow's Shell by shadow.") }
                Row {
                    spacing: 8
                    topPadding: 4
                    Btn { text: I18n.t("GitHub"); sym: "code"; icon: ""; onClicked: page.open("https://github.com/Ponie25/PonieWinShell") }
                    Btn { visible: typeof SettingsBackend.checkUpdates === "function"; text: I18n.t("Update Center"); sym: "system_update_alt"; icon: ""; onClicked: page.Window.window.navigate("update") }
                }
            }
        }

        // ---------- this computer ----------
        SectionTitle { text: I18n.t("This computer"); sub: I18n.t("What DarkShadow's Shell runs on.") }
        Grid {
            id: grid
            width: parent.width
            columns: width > 640 ? 2 : 1
            columnSpacing: 10
            rowSpacing: 10
            Repeater {
                model: [
                    { k: "os", n: "System", g: "" }, { k: "kernel", n: "Kernel", g: "" },
                    { k: info.rust ? "rust" : "python", n: info.rust ? "Rust" : "Python", g: "" }, { k: "qs", n: "Qt Quick", g: "" },
                    { k: "cpu", n: "Processor", g: "" }, { k: "gpu", n: "Graphics", g: "" },
                    { k: "mem", n: "Memory", g: String.fromCodePoint(0xF035B) }, { k: "up", n: "Up for", g: "" }
                ]
                delegate: Rectangle {
                    width: (grid.width - (grid.columns - 1) * 10) / grid.columns
                    height: 64
                    radius: M3.sq ? 0 : (M3.rM)
                    color: M3.surfaceC
                    Rectangle {
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        width: 38; height: 38; radius: M3.sq ? 0 : (19); color: M3.secondaryContainer
                        T { kind: "icon"; anchors.centerIn: parent; text: modelData.g; font.pixelSize: 15; color: M3.inkSecondaryC }
                    }
                    Column {
                        x: 64; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 64 - 14
                        spacing: 2
                        T { text: I18n.t(modelData.n); font.pixelSize: 11; color: M3.inkDim }
                        T { text: page.info[modelData.k] || "—"; font.pixelSize: 14; font.weight: Font.Medium; width: parent.width; elide: Text.ElideRight }
                    }
                }
            }
        }

        // ---------- made with ----------
        SectionTitle { text: I18n.t("Made with"); sub: I18n.t("Open source projects that make this possible.") }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: [
                    { n: "Komorebi", u: "https://github.com/LGUG2Z/komorebi" },
                    { n: "Qt", u: "https://www.qt.io" }, info.rust ? { n: "Rust", u: "https://www.rust-lang.org" } : { n: "Python", u: "https://www.python.org" },
                    { n: "DarkShadowShell", u: "https://github.com/shadowww-dev/DarkShadowShell" },
                    { n: "fedyaqq34356: hyprdots", u: "https://github.com/fedyaqq34356/hyprdots" }
                ]
                delegate: Rectangle {
                    width: mt.implicitWidth + 34; height: 38; radius: M3.sq ? 0 : (19)
                    color: mm.containsMouse ? M3.surfaceHigh : "transparent"
                    border.width: 1; border.color: M3.outlineVariant
                    Behavior on color { ColorAnimation { duration: 140 } }
                    T { id: mt; anchors.centerIn: parent; text: modelData.n + "  ↗"; font.pixelSize: 13 }
                    MouseArea { id: mm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: page.open(modelData.u) }
                }
            }
        }
        T { kind: "reading"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 11; color: M3.inkDim; topPadding: 8
            text: I18n.t("Settings follow the ideas of Material 3 (tonal colors from your theme, round shapes, calm motion), drawn our own way.") }
        T { kind: "reading"; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 11; color: M3.inkDim; topPadding: 4
            text: I18n.t("The island idea comes from hyprdots by fedyaqq34356. Thank you!") }
    }
}
