pragma Singleton
import QtQuick
import PonieShell.Backend 1.0

// 1-1 Wm.qml API backed by Komorebi IPC (ponieshell/backend/komorebi_wm.py)
QtObject {
    id: wm
    readonly property string name: WmBackend.name
    readonly property int tick: WmBackend.tick
    readonly property int focusedId: WmBackend.focusedId

    function occupied(n) {
        const _t = tick
        return WmBackend.occupied(n)
    }

    function maxWs(min) {
        const _t = tick
        return WmBackend.maxWs(min || 1)
    }

    function goWs(n) {
        WmBackend.goWs(n)
    }
}
