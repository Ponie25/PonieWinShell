pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// Player.qml @ f311fd2. MediaBackend selects the first playing session, else the first.
QtObject {
    id: pl
    // how many places show the player right now (0: nothing ticks)
    property int users: 0
    function hold() { users++ }
    function release() { users = Math.max(0, users - 1) }
    readonly property bool running: users > 0
    readonly property var p: MediaBackend.data.identity !== undefined ? MediaBackend.data : null
    readonly property bool has: p !== null
    readonly property bool playing: p ? p.playing : false
    readonly property string title: p ? (p.title || "Unknown") : Tr.t("Nothing playing")
    readonly property string artist: p ? (p.artist || "") : ""
    readonly property string album: p ? (p.album || "") : ""
    readonly property string art: p ? (p.art || "") : ""
    readonly property real length: p && p.length > 0 ? p.length : 0
    readonly property real pos: MediaBackend.position
    readonly property real frac: length > 0 ? Math.max(0, Math.min(1, pos / length)) : 0
    property Timer tick: Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: pl.running && pl.playing
        onTriggered: MediaBackend.tick()
    }
    function toggle() { MediaBackend.command("toggle", 0) }
    function next() { MediaBackend.command("next", 0) }
    function prev() { MediaBackend.command("prev", 0) }
    function seekBy(s) { if (p && length > 0) MediaBackend.command("seek", pos + s) }
    function seekTo(f) { if (p && length > 0) MediaBackend.command("seek", f * length) }
    function clock(sec) { const v = Math.max(0, Math.floor(sec)); const m = Math.floor(v / 60), s = v % 60; return m + ":" + (s < 10 ? "0" + s : s) }
}
