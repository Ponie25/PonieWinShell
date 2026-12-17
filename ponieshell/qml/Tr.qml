pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/Tr.qml
QtObject {
    id: tr
    readonly property string lang: {
        const l = ConfigBackend.settingsAppConfig.lang
        return (typeof l === "string" && /^[a-zA-Z-]{2,6}$/.test(l)) ? l : "en"
    }
    property var table: ({})
    readonly property var loc: Qt.locale(lang === "en" ? "en_US" : lang.replace("-", "_"))
    function t(s) { const v = table[s]; return v !== undefined ? v : s }
    function cap(s) { return s.length ? s.charAt(0).toUpperCase() + s.slice(1) : s }
    readonly property var enDays: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    readonly property var enShortDays: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    readonly property var enMonths: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    function day(i) { return lang === "en" ? enDays[i] : cap(loc.standaloneDayName(i === 0 ? 7 : i, Locale.LongFormat)) }
    function shortDay(i) { return lang === "en" ? enShortDays[i] : cap(loc.dayName(i === 0 ? 7 : i, Locale.ShortFormat)) }
    function month(i, of) { return lang === "en" ? enMonths[i] : (of ? loc.monthName(i + 1, Locale.LongFormat) : cap(loc.standaloneMonthName(i + 1, Locale.LongFormat))) }
    function week(narrow) {
        const o = []
        for (let k = 1; k <= 7; k++) {
            if (lang === "en") o.push(narrow ? "MTWTFSS"[k - 1] : ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][k - 1])
            else o.push(cap(loc.standaloneDayName(k, narrow ? Locale.NarrowFormat : Locale.ShortFormat)).slice(0, narrow ? 1 : 2))
        }
        return o
    }
}
