.pragma library

var columns = 4
var controls = {
    brightness: { label: "Brightness", icon: "brightness_6", glyph: "󰃟", sizes: ["2x1", "4x1", "1x2"], size: "4x1", kind: "slider" },
    wifi: { label: "Wi-Fi", icon: "wifi", glyph: "", sizes: ["1x1", "2x1", "1x2", "2x2"], size: "2x1", group: "Connections", more: true, bar: "network" },
    bluetooth: { label: "Bluetooth", icon: "bluetooth", glyph: "", sizes: ["1x1", "2x1", "1x2", "2x2"], size: "2x1", group: "Connections", more: true, bar: "bluetooth" },
    volume: { label: "Volume", icon: "volume_up", glyph: "󰕾", group: "Audio", sizes: ["1x1", "2x1", "4x1", "1x2"], size: "2x1", kind: "slider", bar: "volume" },
    output: { label: "Audio output", short: "Output", icon: "speaker", glyph: "󰓃", group: "Audio", sizes: ["2x1", "1x2", "4x1", "2x2"], size: "2x1", kind: "output", bar: "volume" },
    mic: { label: "Microphone", icon: "mic", glyph: "󰍬", group: "Audio", sizes: ["1x1", "2x1", "4x1", "1x2"], size: "2x1", kind: "slider" },
    dnd: { label: "Do Not Disturb", short: "Quiet", icon: "do_not_disturb_on", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    nightlight: { label: "Night light", icon: "nightlight", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    awake: { label: "Keep awake", icon: "coffee", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    airplane: { label: "Airplane", short: "Flight mode", icon: "airplanemode_active", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    screenshot: { label: "Screenshot", short: "Capture", icon: "screenshot_region", glyph: "", sizes: ["1x1", "2x1"], size: "1x1" },
    record: { label: "Record", icon: "radio_button_checked", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    profile: { label: "Power profile", short: "Power", icon: "balance", glyph: "", sizes: ["1x1", "2x1", "1x2"], size: "1x1" },
    terminal: { label: "Terminal", icon: "terminal", glyph: "", sizes: ["1x1", "2x1"], size: "1x1" },
    media: { label: "Now playing", icon: "music_note", glyph: "", group: "Audio", sizes: ["4x1", "2x2", "4x2"], size: "4x2", kind: "media", bar: "music" },
    muteMic: { label: "Mute microphone", short: "Mute mic", icon: "mic_off", glyph: "󰍭", group: "Audio", sizes: ["1x1", "2x1", "1x2"], size: "2x1" },
    clipboard: { label: "Clipboard history", short: "Clipboard", icon: "content_paste", glyph: "󰅌", sizes: ["1x1", "2x1"], size: "2x1" }
}
var defaultOrder = ["brightness", "volume", "mic", "wifi", "bluetooth", "dnd", "nightlight", "awake",
                    "airplane", "screenshot", "record", "profile", "terminal", "media"]

function defaults() {
    return defaultOrder.map(key => ({ key, size: controls[key].size }))
}

// Proportions from the macOS User Guide Control Center illustration at 2x.
// Four 62-point cells and three 11-point gutters span 281 points.
var glassCell = 62
var glassGap = 11
var glassStep = glassCell + glassGap
var glassWidth = columns * glassStep - glassGap

// Match the horizontal slider's existing 32-point interaction height.
var audioHeight = 32

function compactAudio(tile, golden) {
    return golden && tile.w === columns && tile.h === 1 && (tile.key === "volume" || tile.key === "mic")
}

function glassDefaults(golden) {
    const order = ["wifi", "media", "bluetooth", "profile", "screenshot", "record",
                   "terminal", "awake", "dnd", "brightness", "volume", "mic"]
    const sizes = { media: "2x2", profile: "2x1", dnd: "2x1", volume: "4x1", mic: "4x1" }
    if (golden) {
        // Retain the Windows output selector next to Focus. The existing packer
        // removes unsupported controls and compacts the remaining rows.
        order.splice(order.indexOf("brightness"), 0, "output", "airplane", "nightlight")
    }
    return order.map(key => ({ key, size: sizes[key] || controls[key].size }))
}

// Windows ships native/src/defaults.json in addition to the QML fallback.
function isStock(items) {
    return isDefault(items) || items.map(i => i.key + i.size).join(" ") ===
        "brightness4x1 volume2x1 mic2x1 wifi2x1 bluetooth2x1 profile2x1 dnd1x1 airplane1x1 " +
        "output2x2 record1x1 screenshot1x1 nightlight1x1 awake1x1 media4x2 terminal1x1"
}

function isDefault(items) {
    return items.length === defaultOrder.length && items.every((item, index) =>
        item.key === defaultOrder[index] && item.size === controls[item.key].size)
}

function previewTile(key, size) {
    return { key, size, w: Number(size[0]), h: Number(size[2]) }
}

function singleRowHeight(tile) {
    const control = controls[tile.key]
    if (control.kind === "slider" && tile.w > 1) return 46
    if (control.kind === "media" || ((control.more || control.kind === "output") && tile.w > 1)) return 64
    return 70
}

function read(text) {
    try {
        const data = JSON.parse(text)
        if (!data || data.version !== 1 || !Array.isArray(data.items)) return defaults()
        const seen = new Set()
        const items = []
        for (const item of data.items) {
            if (!item || !Object.prototype.hasOwnProperty.call(controls, item.key) || seen.has(item.key)) continue
            const control = controls[item.key]
            seen.add(item.key)
            items.push({ key: item.key, size: control.sizes.includes(item.size) ? item.size : control.size })
        }
        return items
    } catch (_) {
        return defaults()
    }
}

function pack(items, glass, golden) {
    const rows = []
    const tiles = []
    for (const item of items) {
        const w = Number(item.size[0]), h = Number(item.size[2])
        // Find the first free rectangle. Later small controls can fill gaps beside a wider or taller control.
        for (let cell = 0; ; cell++) {
            const x = cell % columns, y = Math.floor(cell / columns)
            if (x + w > columns) continue
            const mask = ((1 << w) - 1) << x
            if (((rows[y] || 0) & mask) || (h === 2 && ((rows[y + 1] || 0) & mask))) continue
            rows[y] = (rows[y] || 0) | mask
            if (h === 2) rows[y + 1] = (rows[y + 1] || 0) | mask
            tiles.push({ key: item.key, size: item.size, x, y, w, h })
            break
        }
    }
    const heights = Array(rows.length).fill(glass ? glassCell : 0)
    for (const tile of tiles) {
        if (glass) {
            // A full-width row has no neighboring tile or second row to resize.
            if (compactAudio(tile, golden))
                heights[tile.y] = audioHeight
        } else if (tile.h === 1) heights[tile.y] = Math.max(heights[tile.y], singleRowHeight(tile))
    }
    for (const tile of tiles) {
        if (glass || tile.h === 1) continue
        const kind = controls[tile.key].kind
        const minimum = kind === "media" && tile.w === 4 ? 176 : (kind === "slider" ? 132 : 148)
        const row = tile.y
        heights[row] = heights[row] || 46
        heights[row + 1] = heights[row + 1] || 46
        const additional = Math.max(0, minimum - heights[row] - heights[row + 1] - 8)
        heights[row] += Math.floor(additional / 2)
        heights[row + 1] += Math.ceil(additional / 2)
    }
    const offsets = [0]
    for (let row = 0; row < heights.length - 1; row++) {
        const gap = glass ? glassGap : heights[row] === 70 && heights[row + 1] === 70 ? 8 : 10
        offsets.push(offsets[row] + heights[row] + gap)
    }
    for (const tile of tiles) {
        const bottom = tile.y + tile.h - 1
        tile.top = offsets[tile.y]
        tile.height = offsets[bottom] + heights[bottom] - tile.top
    }
    return { rows: rows.length, tiles, height: rows.length ? offsets[rows.length - 1] + heights[rows.length - 1] : 0 }
}

function resize(items, key, size) {
    if (!controls[key]?.sizes.includes(size)) return items
    return items.map(item => item.key === key ? { key, size } : item)
}

function snapSize(tile, dx, dy) {
    const w = tile.w + dx, h = tile.h + dy
    const vertical = Math.abs(dy) > Math.abs(dx)
    let best = tile.size, distance = Infinity
    for (const size of controls[tile.key].sizes) {
        const score = Math.pow(Number(size[0]) - w, 2) * (vertical ? 0.05 : 1)
                    + Math.pow(Number(size[2]) - h, 2) * (vertical ? 1 : 0.05)
        if (score < distance || (score === distance && size === tile.size)) {
            best = size
            distance = score
        }
    }
    return best
}

function move(items, from, to) {
    const next = items.slice()
    next.splice(to, 0, next.splice(from, 1)[0])
    return next
}

function mergeVisible(items, arranged, hidden) {
    const merged = []
    let index = 0
    for (const item of items) {
        if (hidden.includes(item.key)) merged.push(item)
        else if (index < arranged.length) merged.push(arranged[index++])
    }
    return merged.concat(arranged.slice(index))
}

function placeNear(items, key, x, y, glass, golden) {
    const step = glass ? glassStep : 78
    const from = items.findIndex(item => item.key === key)
    if (from < 0) return items
    const origin = pack(items, glass, golden).tiles[from]
    let best = items, distance = Math.pow(origin.x - x, 2) + Math.pow((origin.top - y) / step, 2)
    for (let to = 0; to < items.length; to++) {
        if (to === from) continue
        const candidate = move(items, from, to)
        const tile = pack(candidate, glass, golden).tiles[to]
        const score = Math.pow(tile.x - x, 2) + Math.pow((tile.top - y) / step, 2)
        if (score < distance) {
            best = candidate
            distance = score
        }
    }
    return best
}
