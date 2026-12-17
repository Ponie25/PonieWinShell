pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// Sfx.qml @ f311fd2. The Windows bridge replaces the pw-play fallback.
QtObject {
    id: sfx
    readonly property var opt: ConfigBackend.sfxConfig
    readonly property bool enabled: opt.enabled
    readonly property int volume: opt.volume
    readonly property string pack: opt.pack
    property var lastAt: ({})
    readonly property var kinds: ({ click: "click", select: "click", done: "click", "switch-on": "switch", "switch-off": "switch",
                                    slide: "slider", type: "typing",
                                    "page-next": "click", "page-prev": "click", add: "click", remove: "click" })
    // the same sound again this soon is skipped (typing, sliding)
    readonly property var gaps: ({ slide: 45, type: 30, click: 35 })

    function allowed(ev) {
        if (!enabled || volume <= 0) return false
        if (ev.indexOf("intro/") === 0) return true          // the welcome intro and the tour: only the main switch
        return opt[kinds[ev] || "click"] !== false
    }
    function play(ev, outside) {
        if (!allowed(ev)) return
        const now = Date.now(), g = outside ? 0 : (gaps[ev] || 0)
        if (g > 0 && lastAt[ev] && now - lastAt[ev] < g) return
        lastAt[ev] = now
        AudioBackend.playEffect(pack, ev, volume)
    }
}
