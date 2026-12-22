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

    // Only the WM knows which rules it actually applied, including after
    // reconnect, a malformed profile or fallback to an older executable.
    readonly property int lastPin: WmBackend.reservedUntil || 0

    function visibleIds(count, focused, spaces, snapshot) {
        const until = snapshot?.reservedUntil ?? lastPin
        const ids = []
        for (let id = 1; id <= count; ++id) {
            if (id >= until || id === focused || spaces?.[id-1]?.length ||
                (snapshot?.occupied?.[id-1] ?? occupied(id))) ids.push(id)
        }
        return ids
    }

    function barIds(min) {
        const ids = visibleIds(maxWs(min), focusedId, null)
        if (ids.length <= 20) return ids
        // A spare after pin 20 is still reachable. Window the buttons around
        // focus, not the underlying workspace numbers used for dispatch.
        const start = Math.max(0, Math.min(ids.indexOf(focusedId) - 9, ids.length - 20))
        return ids.slice(start, start + 20)
    }

    // Freeze the physical index mapping for each Overview snapshot. Tiles use
    // dense rows locally; selection and drag/drop translate back at IPC time.
    function projectOverview(raw) {
        if (!raw.spaces?.length) return raw
        const ids = visibleIds(raw.spaces.length, raw.active+1, raw.spaces, raw)
        const slots = ids.map(id => id-1)
        const spaces = slots.map((slot, row) =>
            raw.spaces[slot].map(tile => Object.assign({},tile,{ws:row})))
        return Object.assign({},raw,{slots:slots, spaces:spaces, active:slots.indexOf(raw.active)})
    }

    function goWs(n, min) {
        WmBackend.goWs(n, min || 1)
    }
}
