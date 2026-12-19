pragma Singleton
import PonieShell.Backend 1.0
import QtQuick

// V6.11: the words of the song that plays, for everything that shows them (the music card of the bar, the Lyrics
// widget, Vibe > Lyrics on the desktop). One lookup per song (rice-lyrics, LRCLIB), only while something shows
// them (LyricsUser), instead of one for each.
// now: where the song is, in seconds, moving smoothly between the player's once-a-second answers, so a line can
// fill word by word. cur: the line being sung (-1 before the first).
QtObject {
    id: ly
    property int users: 0
    property var lines: []              // [[seconds, text], ...]
    property string plain: ""
    property bool lyOff: false
    property bool loading: false
    property string songKey: ""
    readonly property bool on: users > 0
    readonly property string want: Player.has && on ? Player.artist + "|" + Player.title : ""
    onWantChanged: {
        // Don't display the previous song or accept its reply during the lookup delay.
        if (want && want !== songKey) {
            songKey = ""; lines = []; plain = ""; loading = true
        }
        lookT.restart()
    }
    property Timer lookT: Timer { interval: 500; onTriggered: ly.look() }
    readonly property bool hasSong: Player.has
    onHasSongChanged: if (!hasSong) { lines = []; plain = ""; songKey = ""; loading = false }
    function look() {
        if (want === "" || want === songKey) return
        songKey = want; lines = []; plain = ""
        loading = true
        MediaBackend.lyrics(songKey, Player.artist, Player.title, Player.album, Math.round(Player.length))
    }
    property Connections settings: Connections {
        target: ConfigBackend
        function onLyricsChanged() { ly.songKey = ""; ly.look() }
    }
    property Connections result: Connections {
        target: MediaBackend
        function onLyricsReady(key, data) {
            if (key !== ly.songKey) return
            const j = JSON.parse(data)
            ly.loading = false
            ly.lines = j.synced || []
            ly.plain = j.plain || ""
            ly.lyOff = j.off === true
        }
    }

    // ---------- the time, smooth ----------
    property real now: 0
    property double stamp: 0
    readonly property real rate: Player.p?.playbackRate > 0 ? Player.p.playbackRate : 1
    function anchor() {
        stamp = Date.now()
        now = Player.pos
    }
    onOnChanged: if (on) anchor()
    onRateChanged: anchor()
    property Connections pc: Connections {
        target: Player
        function onPosChanged() { ly.anchor() }
        function onPlayingChanged() { ly.anchor() }
    }
    property Timer tick: Timer {
        interval: 33; repeat: true
        running: ly.on && Player.playing && ly.lines.length > 0
        onTriggered: {
            if (!ly.stamp) ly.anchor()
            const time = Player.pos + Math.max(0, Date.now() - ly.stamp) * ly.rate / 1000
            ly.now = Player.length > 0 ? Math.min(time, Player.length) : time
        }
    }
    readonly property int cur: {
        const l = lines, t = now + 0.15
        let k = -1
        for (let i = 0; i < l.length; i++) { if (l[i][0] <= t) k = i; else break }
        return k
    }
    function textAt(i) { return i >= 0 && i < lines.length ? String(lines[i][1] || "") : "" }
    function startAt(i) { return i >= 0 && i < lines.length ? lines[i][0] : 0 }
    function endAt(i) { return i + 1 < lines.length ? lines[i + 1][0] : startAt(i) + 6 }
}
