pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Fonts.qml
QtObject {
    id: f
    readonly property string nerdDef: has("JetBrainsMono Nerd Font") ? "JetBrainsMono Nerd Font" : (has("Cascadia Mono") ? "Cascadia Mono" : "Consolas")
    readonly property var fams: Qt.fontFamilies()
    function has(n) { return fams.indexOf(n) >= 0 }
    readonly property bool symbols: has("Material Symbols Rounded")
    readonly property string ui: has("Google Sans Flex") ? "Google Sans Flex" : (has("Rubik") ? "Rubik" : (has("Inter") ? "Inter" : "Segoe UI"))
    readonly property string code: has("Google Sans Code") ? "Google Sans Code" : nerdDef

    readonly property var cfg: ConfigBackend.fontsConfig
    readonly property int v: cfg.v !== undefined ? Number(cfg.v) : 2
    readonly property string rMain: cfg.main || ""
    readonly property string rNumbers: cfg.numbers || ""
    readonly property string rTitle: cfg.title || ""
    readonly property string rReading: cfg.reading || ""
    readonly property string rMono: cfg.mono || ""
    readonly property string rIcons: cfg.icons || ""

    function pick(r) { return r === "" || (v < 2 && r === "JetBrainsMono Nerd Font") || !has(r) ? ui : r }

    readonly property string main: pick(rMain)
    readonly property string numbers: pick(rNumbers)
    readonly property string title: pick(rTitle)
    readonly property string reading: pick(rReading)
    readonly property string mono: rMono !== "" && has(rMono) ? rMono : nerdDef
    readonly property string icons: rIcons !== "" && has(rIcons) ? rIcons : nerdDef

    function family(kind) {
        switch (kind) {
        case "title": return title
        case "number": return numbers
        case "mono": return mono
        case "code": return code
        case "icon": return icons
        case "reading": return reading
        default: return main
        }
    }
}
