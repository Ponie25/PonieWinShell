pragma Singleton
import QtQuick

// Interface sounds (Settings > Sfx & sounds). Sfx.play("click") anywhere in this shell.
// Only DarkShadow's Shell's own parts use it, never other apps.
QtObject {
    id: sfx
    property bool enabled: true
    // nothing plays until your settings are read (else a sound could slip out while they are off)
    property bool loaded: false
    property int volume: 45
    property string pack: "tap"
    property var opt: ({ click: true, "switch": true, slider: true, typing: true, music: true })
    property var lastAt: ({})
    readonly property var kinds: ({ click: "click", select: "click", done: "click", "switch-on": "switch", "switch-off": "switch",
                                    slide: "slider", type: "typing" })
    // the same sound again this soon is skipped (typing, sliding)
    readonly property var gaps: ({ slide: 45, type: 30, click: 35 })

    function allowed(ev) {
        if (!loaded || !enabled || volume <= 0) return false
        if (ev.indexOf("intro/") === 0) return true          // the welcome intro and the tour: only the main switch
        return opt[kinds[ev] || "click"] !== false
    }
    function play(ev, outside) {
        if (!allowed(ev)) return
        const now = Date.now(), g = outside ? 0 : (gaps[ev] || 0)
        if (g > 0 && lastAt[ev] && now - lastAt[ev] < g) return
        lastAt[ev] = now
        SettingsBackend.sound(pack, ev, volume)
    }
    function applyCfg(t) {
        try {
            const j = JSON.parse(t)
            if (typeof j.enabled === "boolean") enabled = j.enabled
            if (j.volume !== undefined) volume = Math.max(0, Math.min(100, Number(j.volume)))
            if (j.pack) pack = j.pack
            const o = {}
            for (const k of ["click", "switch", "slider", "typing", "music"]) o[k] = j[k] !== false
            opt = o
        } catch (e) { }
        loaded = true
    }
    property ProfileSection config: ProfileSection { name: "sfx"; onLoaded: sfx.applyCfg(text()) }
}
