pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// CavaFeed.qml @ f311fd2. The Windows render loopback is shared by all listeners.
QtObject {
    id: feed
    property int users: 0
    property var bands: []
    signal frame()
    readonly property int rate: Look.fps || Math.round(ConfigBackend.primaryDisplay?.refreshRate || 0)
    function sync() {
        AudioBackend.spectrum(users > 0, rate)
        if (users <= 0) bands = []
    }
    onUsersChanged: sync()
    onRateChanged: if (users > 0) sync()
    property Connections source: Connections {
        target: AudioBackend
        enabled: feed.users > 0
        function onSpectrumFrame(levels) { feed.bands = levels; feed.frame() }
    }
}
