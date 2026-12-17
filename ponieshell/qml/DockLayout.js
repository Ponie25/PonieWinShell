.pragma library

function order(config) {
    const modules = Array.isArray(config.mods) ? config.mods : ["music"]
    if (modules.includes("apps")) return modules
    return (config.pinButton !== false ? ["pin"] : []).concat(["apps"], modules,
        config.appsButton !== false ? ["launcher"] : [])
}

function parts(config) {
    return order(config).filter(name => (name !== "pin" || config.pinButton !== false)
        && (name !== "launcher" || config.appsButton !== false))
}

// The shell's file and media apps share Quickshell's window ID. Their titles distinguish their desktop entries.
function windowKey(appId, title) {
    const id = String(appId || "").toLowerCase()
    if (id === "" || id.indexOf("quickshell") >= 0) {
        const m = /^(Files|Photos|Music|Videos)( — |$)/.exec(String(title || ""))
        if (m) return "darkshadow-" + m[1].toLowerCase()
    }
    return id
}

function entryId(entry) {
    return entry ? String(entry.id || "").replace(/\.desktop$/, "") : ""
}

function appId(app) {
    return entryId(app.entry) || app.key
}

function apps(pins, entries, windows, lookup) {
    const index = new Map()
    for (const entry of entries) {
        const id = entryId(entry).toLowerCase()
        const cmd = entry.command && entry.command.length ? String(entry.command[0]).split("/").pop().toLowerCase() : ""
        for (const key of [id, String(entry.startupClass || "").toLowerCase(), String(entry.name || "").toLowerCase(), cmd, id.split(".").pop()]) {
            if (key && !index.has(key)) index.set(key, entry)
        }
    }
    const open = windows.map(window => ({ window: window, key: windowKey(window.appId, window.title) }))
    const used = new Set()
    const found = new Set()
    const items = []
    for (const pin of pins) {
        const key = pin.toLowerCase()
        const entry = lookup(pin) || index.get(key)
        const ids = [key, entryId(entry).toLowerCase(), String(entry && entry.startupClass || "").toLowerCase()]
        const match = open.find(item => item.key && ids.includes(item.key))
        const app = { entry: entry, tl: match ? match.window : null, key: pin, pin: true }
        if (match) used.add(match.key)
        if (found.has(appId(app))) continue
        items.push(app)
        found.add(appId(app))
    }
    for (const item of open) {
        if (!item.key || used.has(item.key)) continue
        used.add(item.key)
        const entry = lookup(item.key.startsWith("darkshadow-") ? item.key : item.window.appId)
        const app = { entry: entry, tl: item.window, key: item.key, pin: false }
        if (found.has(appId(app))) continue
        items.push(app)
        found.add(appId(app))
    }
    return items
}

function defaults(modules, items) {
    const pinned = []
    const running = []
    for (const app of items) (app.pin ? pinned : running).push("app:" + appId(app))
    const result = []
    for (const name of modules) {
        if (name !== "apps") result.push(["mod:" + name])
        else {
            if (pinned.length) result.push(pinned)
            if (running.length) result.push(running)
        }
    }
    return result
}

// Remember the positions of currently closed apps and disabled modules. Newly seen items follow the
// last existing item from their default pill, or get their default pill if they have no anchor.
function resolve(defaults, saved) {
    if (!Array.isArray(saved)) return defaults.map(group => group.slice())
    const seen = new Set()
    const groups = []
    const placements = new Map()
    for (const group of saved) {
        if (!Array.isArray(group)) continue
        const copy = []
        for (const key of group) {
            if (typeof key !== "string" || seen.has(key)) continue
            copy.push(key)
            seen.add(key)
            placements.set(key, copy)
        }
        if (copy.length) groups.push(copy)
    }
    let preceding = null
    for (let index = 0; index < defaults.length; index++) {
        const group = defaults[index]
        const missing = group.filter(key => !seen.has(key))
        const anchor = group.slice().reverse().find(key => seen.has(key))
        if (anchor) {
            preceding = placements.get(anchor)
            if (missing.length) preceding.splice(preceding.indexOf(anchor) + 1, 0, ...missing)
        } else if (missing.length) {
            const following = flatten(defaults.slice(index + 1)).find(key => seen.has(key))
            const at = preceding ? groups.indexOf(preceding) + 1
                : following ? groups.indexOf(placements.get(following)) : groups.length
            groups.splice(at, 0, missing)
            preceding = missing
        }
    }
    return groups
}

function flatten(groups) {
    return [].concat(...groups)
}

function visible(groups, defaults) {
    const active = new Set(flatten(defaults))
    return groups.map(group => group.filter(key => active.has(key))).filter(group => group.length)
}

function move(groups, name, before, join) {
    const next = groups.map(group => group.filter(key => key !== name)).filter(group => group.length)
    const match = join && next.find(group => group.includes(join))
    if (match) {
        const at = match.indexOf(before)
        match.splice(at < 0 ? match.length : at, 0, name)
    } else {
        const i = next.findIndex(group => group.includes(before))
        if (i < 0) next.push([name])
        else {
            const group = next[i]
            const at = group.indexOf(before)
            if (at === 0) next.splice(i, 0, [name])
            else next.splice(i + 1, 0, [name], group.splice(at))
        }
    }
    return next
}
