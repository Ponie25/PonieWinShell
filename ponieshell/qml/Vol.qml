pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// Vol.qml @ f311fd2. PipeWire's default sink is the Windows multimedia endpoint.
QtObject {
    readonly property var cfg: ConfigBackend.soundConfig
    readonly property string curve: cfg.curve === "natural" ? "natural" : "gentle"
    readonly property real max: [100, 125, 150].indexOf(Number(cfg.max)) >= 0 ? Number(cfg.max) / 100 : 1
    readonly property real p: curve === "natural" ? 3 : 1.8
    function ui(v) { return Math.max(0, Math.min(1, Math.pow(Math.max(0, v) / max, 3 / p))) }
    function pw(d) { return max * Math.pow(Math.max(0, Math.min(1, d)), p / 3) }
    readonly property real level: ui(AudioBackend.volume)
    readonly property bool muted: AudioBackend.muted
    readonly property bool micMuted: AudioBackend.micMuted
    function of(sink) { return sink === "mic" ? ui(AudioBackend.micVolume) : level }
    function set(sink, d) {
        const mic = sink === "mic"
        AudioBackend.setMute(mic, false)
        if (mic) AudioBackend.setMicVolume(pw(d))
        else AudioBackend.setVolume(pw(d))
    }
    function nudge(sink, dd) {
        if (dd > 0) AudioBackend.setMute(false, false)
        AudioBackend.setVolume(pw(level + dd))
    }
    function toggleMute() { AudioBackend.setMute(false, !muted) }
    function toggleMic() { AudioBackend.setMute(true, !micMuted) }
}
