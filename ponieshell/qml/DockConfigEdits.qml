import QtQuick

Item {
    id: edits
    required property var backend
    visible: false
    property var saved: ({})
    // Qt exposes nested QVariantLists as sequences. DockLayout expects the
    // native JS arrays produced by the original JSON reader (mods and pillGroups).
    readonly property var storedConfig: JSON.parse(JSON.stringify(saved || {}))
    property var previewValues: ({})
    property var queue: []
    property var current: null
    readonly property var config: {
        const result = Object.assign({}, storedConfig)
        if (current) apply(result, current)
        for (const write of queue) apply(result, write)
        return Object.assign(result, previewValues)
    }

    function apply(result, write) {
        if (write.pin === undefined) result[write.key] = write.value
        else {
            const apps = result.apps || []
            const present = apps.includes(write.value)
            if (write.pin && !present) result.apps = apps.concat([write.value]).slice(0, 24)
            else if (!write.pin && present) result.apps = apps.filter(id => id !== write.value)
        }
    }

    function preview(key, value) {
        const next = Object.assign({}, previewValues)
        next[key] = value
        previewValues = next
    }

    function commit(write) {
        queue = queue.concat([write])
        if (previewValues[write.key] !== undefined) {
            const next = Object.assign({}, previewValues)
            delete next[write.key]
            previewValues = next
        }
        send()
    }

    function setKey(key, value) {
        let stored = value
        if (key === "mods") stored = value === "none" || value === "" ? [] : String(value).split(",")
        if (key === "groupOpacity" && value === "auto") stored = null
        else if (key.endsWith("Opacity") || key === "opacity") stored = Number(value)
        commit({ key: key, value: stored })
    }

    function setApps(items) {
        const apps = Array.from(new Set(items)).slice(0, 24)
        commit({ key: "apps", value: apps })
    }

    function setPin(id, pinned) {
        if (!id || (pinned && (config.apps || []).length >= 24)) return
        commit({ key: "apps", value: id, pin: pinned })
    }

    function setGroups(groups) {
        commit({ key: "pillGroups", value: groups })
    }

    function send() {
        if (current || !queue.length) return
        current = queue[0]
        queue = queue.slice(1)
        const result = Object.assign({}, storedConfig)
        apply(result, current)
        if (!backend.setDesktop("dock", current.key, JSON.stringify(result[current.key])))
            console.warn("Could not save the dock setting", current.key)
        current = null
        if (queue.length) Qt.callLater(send)
    }
}
