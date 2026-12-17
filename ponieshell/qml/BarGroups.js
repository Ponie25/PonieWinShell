.pragma library

// Exact port of PonieShadowShell @ f311fd2 quickshell/rice-desktop/BarGroups.js
function partition(modules, saved, singletons) {
    if (!Array.isArray(saved))
        return singletons ? modules.map(module => [module]) : modules.length ? [modules] : []

    const membership = new Map()
    saved.forEach((group, index) => {
        if (Array.isArray(group)) group.forEach(module => membership.set(module, index))
    })
    let current = membership.get(modules.find(module => membership.has(module)))
    const groups = []
    for (const module of modules) {
        const next = membership.has(module) ? membership.get(module) : current
        if (!groups.length || next !== current) groups.push([])
        groups[groups.length - 1].push(module)
        current = next
    }
    return groups
}
