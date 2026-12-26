import QtQuick

// System > Keybinds, from rice-settings/KeybindsPage.qml. Show only shell hotkeys.
Item {
    id: page
    readonly property var bindings: ShellConfig.windowsOverrides.shortcuts
    readonly property var actions: JSON.parse(SettingsBackend.shortcuts)
    property string q: ""
    ProfileSection { id: hotcorner; name: "hotcorner" }
    ProfileSection { id: workspaceKeys; name: "settings_app" }
    readonly property bool extendedKeys: workspaceKeys.data.extendedWorkspaceKeys === true

    property var editing: null
    onEnabledChanged: if (!enabled) editing = null
    function keysOf(k) { return (bindings[k] || I18n.t("Off")).replace("Meta+", "Win+").replace(/\+/g, " + ") }
    function save(action, value) {
        if (SettingsBackend.setShortcut(action.key, value)) {
            Window.window.status = I18n.t("Applied")
            editing = null
        }
    }
    function match(k) {
        const s = q.toLowerCase()
        return !s || keysOf(k.key).toLowerCase().includes(s) || k.label.toLowerCase().includes(s)
    }

    // one key, drawn as a key cap
    component Cap: Rectangle {
        property string label: ""
        readonly property bool plus: label === "+"
        width: plus ? lt.implicitWidth : Math.max(30, lt.implicitWidth + 18)
        height: 30
        radius: M3.sq ? 0 : (9 * M3.shapeK)
        color: plus ? "transparent" : M3.surfaceHighest
        border.width: plus ? 0 : 1
        border.color: M3.outlineVariant
        // the edge under a key
        Rectangle { visible: !parent.plus; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.leftMargin: 4; anchors.rightMargin: 4; height: 2; radius: M3.sq ? 0 : (1); color: M3.alpha(M3.ink, 0.12) }
        T { id: lt; anchors.centerIn: parent; text: parent.label; font.pixelSize: 12; font.weight: parent.plus ? Font.Normal : Font.DemiBold
            color: parent.plus ? M3.inkDim : M3.ink }
    }
    // "Super + Shift + 1" -> caps
    component Caps: Row {
        property string keys: ""
        spacing: 5
        Repeater {
            model: parent.keys.split(" + ").reduce((a, k, i) => i ? a.concat(["+", k]) : [k], [])
            Cap { label: modelData; anchors.verticalCenter: parent ? parent.verticalCenter : undefined }
        }
    }

    PageScroll {
        anchors.fill: parent

        // ---------- the keys you use most ----------
        Rectangle {
            width: parent.width
            height: 196
            radius: M3.sq ? 0 : (M3.rXL)
            color: M3.primaryContainer
            clip: true
            Blob { width: 240; height: 240; x: parent.width - 170; y: -60; kind: "flower"; color: M3.alpha(M3.inkPrimaryC, 0.06) }
            T { x: 24; y: 20; text: I18n.t("KEYS TO KNOW"); font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                color: M3.alpha(M3.inkPrimaryC, 0.75) }
            T { x: 24; y: 40; kind: "title"; text: I18n.t("Win is the key with the Windows logo"); font.pixelSize: 22; font.weight: Font.Medium
                color: M3.inkPrimaryC; width: parent.width - 48; elide: Text.ElideRight }
            Row {
                x: 24; y: 92
                spacing: 12
                Repeater {
                    model: [[page.keysOf("launcher"), I18n.t("Apps"), "apps"],
                            [page.keysOf("notifications"), I18n.t("Control center"), "tune"],
                            [page.keysOf(page.bindings.snip_alt === "Meta+Shift+S" ? "snip_alt" : "snip"), I18n.t("Capture"), "screenshot"],
                            [page.keysOf("snip_full"), I18n.t("Full screen"), "fullscreen"]]
                    delegate: Rectangle {
                        width: (page.width - 48 - 2 * 24 - 36) / 4
                        height: 82
                        radius: M3.sq ? 0 : (M3.rL)
                        color: M3.alpha(M3.surface, 0.55)
                        Row {
                            x: 14; y: 12; spacing: 8
                            Icon { name: modelData[2]; glyph: ""; size: 18; color: M3.inkPrimaryC; anchors.verticalCenter: parent.verticalCenter }
                            T { width: Math.max(1, parent.parent.width - 48); elide: Text.ElideRight; text: modelData[1]; font.pixelSize: 13; font.weight: Font.DemiBold; color: M3.inkPrimaryC; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Caps {
                            x: 14; y: 44; keys: modelData[0]
                            transformOrigin: Item.Left
                            scale: Math.min(1, (parent.width - 2 * x) / Math.max(1, implicitWidth))
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: 48
            Field {
                id: find
                width: parent.width - tourBtn.width - 12
                anchors.verticalCenter: parent.verticalCenter
                placeholder: I18n.t("Find a key")
                onTextChanged: page.q = text.trim()
            }
            Btn {
                id: tourBtn
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: I18n.t("Show me around"); sym: "tour"; icon: ""; variant: "tonal"
                onClicked: page.Window.window.startTour()
            }
        }
        Repeater {
            model: page.actions
            delegate: SettingRow {
                id: row
                readonly property string current: page.bindings[modelData.key]
                visible: page.match(modelData)
                label: I18n.t(modelData.label)
                desc: I18n.t(SettingsBackend.shortcutStatus(modelData.key, current))
                changed: current !== modelData.default
                onResetAsked: page.save(modelData, modelData.default)
                reserved: caps.width + 52
                HoverHandler { id: rowHover }
                Caps {
                    id: caps
                    keys: page.keysOf(modelData.key)
                    anchors.right: pen.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: row.changed ? 1 : 0.95
                    TapHandler { onTapped: page.editing = modelData }
                }
                // change the keys
                Rectangle {
                    id: pen
                    objectName: "edit_" + modelData.key
                    width: 34; height: 34; radius: M3.sq ? 0 : (17)
                    anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                    color: penH.hovered ? M3.secondaryContainer : (rowHover.hovered ? M3.surfaceHighest : "transparent")
                    HoverHandler { id: penH; cursorShape: Qt.PointingHandCursor }
                    Icon { anchors.centerIn: parent; name: "edit"; glyph: "\uf044"; size: 16; color: penH.hovered ? M3.inkSecondaryC : M3.inkDim }
                    TapHandler { onTapped: page.editing = modelData }
                }
            }
        }
        ToggleRow {
            visible: !page.q || ("komorebi workspace alt win ctrl shift phím số " + label).toLowerCase().includes(page.q.toLowerCase())
            label: I18n.lang === "vi" ? "Komorebi · Phím số 5–9 và 0" : "Komorebi · Number keys 5–9 and 0"
            desc: (I18n.lang === "vi" ? "Alt chuyển ô, Win+Ctrl chuyển cột " : "Alt focuses, Win+Ctrl moves a column ")
                  + (page.extendedKeys ? "(1–9, 0)" : "(1–4)")
            checked: page.extendedKeys
            dflt: false
            onToggled: v => workspaceKeys.set("extendedWorkspaceKeys", v)
        }
        SettingRow {
            visible: !page.q || ("komorebi workspace alt win ctrl shift phím số " + label).toLowerCase().includes(page.q.toLowerCase())
            label: I18n.lang === "vi" ? "Win+Shift+1–9, 0 · Chuyển một cửa sổ và đi theo" : "Win+Shift+1–9, 0 · Move one window and follow"
            desc: I18n.lang === "vi" ? "0 là ô 10. Nếu vượt ô dự phòng, lệnh sẽ dừng và báo số ô." : "0 is workspace 10. Beyond the spare, the shortcut reports the limit."
        }
        ToggleRow {
            visible: !page.q
            label: I18n.t("Copy to clipboard")
            desc: I18n.t("Screenshots")
            checked: hotcorner.data.clipboard !== false
            dflt: true
            onToggled: v => hotcorner.set("clipboard", v)
        }
    }

    // ---------- change the keys of one action ----------
    Rectangle {
        anchors.fill: parent
        visible: page.editing !== null
        color: M3.alpha("#000000", 0.45)
        MouseArea { anchors.fill: parent; onClicked: page.editing = null }
        onVisibleChanged: if (visible) {
            const cur = (page.bindings[page.editing.key] ? page.keysOf(page.editing.key) : "").split(" + ")
            ed.key = cur[cur.length - 1]
            ed.mods = { Win: cur.indexOf("Win") >= 0, Ctrl: cur.indexOf("Ctrl") >= 0, Alt: cur.indexOf("Alt") >= 0, Shift: cur.indexOf("Shift") >= 0 }
            cap.forceActiveFocus()
        }
        Rectangle {
            id: ed
            objectName: "shortcutEditor"
            property string key: ""
            property var mods: ({})
            readonly property string human: ["Win", "Ctrl", "Alt", "Shift"].filter(m => mods[m]).concat(key ? [key] : []).join(" + ")
            readonly property string shortcut: human.replace(/ \+ /g, "+").replace("Win+", "Meta+")
            readonly property bool plain: !mods.Win && !mods.Ctrl && !mods.Alt && !/^(F\d+|Print)$/.test(key)
            readonly property string clash: page.editing && key && !plain && page.bindings
                ? SettingsBackend.shortcutConflict(page.editing.key, shortcut) : ""
            readonly property bool replacesSnipping: ["snip", "snip_alt"].includes(page.editing?.key) && shortcut === "Meta+Shift+S"
            width: Math.min(560, parent.width - 48)
            height: col.implicitHeight + 48
            anchors.centerIn: parent
            radius: M3.sq ? 0 : (M3.rXL)
            color: M3.surfaceHigh
            MouseArea { anchors.fill: parent }
            Column {
                id: col
                x: 24; y: 24
                width: parent.width - 48
                spacing: 16
                T { text: I18n.t("Change the keys"); kind: "title"; font.pixelSize: 22 }
                T { text: page.editing ? I18n.t(page.editing.label) : ""; color: M3.inkDim; width: parent.width; wrapMode: Text.WordWrap }
                // the keys to hold
                Row {
                    spacing: 8
                    Repeater {
                        model: ["Win", "Ctrl", "Alt", "Shift"]
                        Rectangle {
                            readonly property bool on: !!ed.mods[modelData]
                            width: ml.implicitWidth + (on ? 40 : 28); height: 36; radius: M3.sq ? 0 : (on ? 18 : 10)
                            color: on ? M3.primary : M3.surfaceHighest
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Row { anchors.centerIn: parent; spacing: 6
                                Icon { visible: parent.parent.on; name: "check"; glyph: "\uf00c"; size: 14; color: M3.inkPrimary; anchors.verticalCenter: parent.verticalCenter }
                                T { id: ml; text: modelData; font.pixelSize: 13; font.weight: Font.Medium; color: parent.parent.on ? M3.inkPrimary : M3.ink; anchors.verticalCenter: parent.verticalCenter } }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { const n = Object.assign({}, ed.mods); n[modelData] = !n[modelData]; ed.mods = n; cap.forceActiveFocus() } }
                        }
                    }
                }
                // press the key
                Rectangle {
                    id: cap
                    width: parent.width; height: 64; radius: M3.sq ? 0 : (M3.rL)
                    color: activeFocus ? M3.alpha(M3.primary, 0.10) : M3.surfaceC
                    border.width: activeFocus ? 2 : 1; border.color: activeFocus ? M3.primary : M3.outlineVariant
                    readonly property bool listening: activeFocus && visible && enabled && Window.active
                    onListeningChanged: SettingsBackend.captureShortcut(listening ? cap : null)
                    T { visible: !ed.key; anchors.centerIn: parent; text: I18n.t("Press a key (a letter, a number, F1 ... F12, Print ...)"); color: M3.inkDim; font.pixelSize: 13 }
                    Caps { visible: !!ed.key; anchors.centerIn: parent; keys: ed.human }
                    MouseArea { anchors.fill: parent; onClicked: cap.forceActiveFocus() }
                    Keys.onPressed: e => {
                        if (e.isAutoRepeat) { e.accepted = true; return }
                        const named = { [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return", [Qt.Key_Space]: "Space", [Qt.Key_Tab]: "Tab",
                            [Qt.Key_Print]: "Print", [Qt.Key_Backspace]: "Backspace", [Qt.Key_Delete]: "Del", [Qt.Key_Insert]: "Ins",
                            [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "PgUp", [Qt.Key_PageDown]: "PgDown",
                            [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right", [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down",
                            [Qt.Key_Minus]: "-", [Qt.Key_Equal]: "=", [Qt.Key_Comma]: ",", [Qt.Key_Period]: ".",
                            [Qt.Key_Slash]: "/", [Qt.Key_Semicolon]: ";", [Qt.Key_BracketLeft]: "[",
                            [Qt.Key_BracketRight]: "]", [Qt.Key_Backslash]: "\\", [Qt.Key_QuoteLeft]: "`",
                            [Qt.Key_Apostrophe]: "'" }
                        let k = ""
                        if (e.key === Qt.Key_Escape) { page.editing = null; e.accepted = true; return }
                        if (e.key >= Qt.Key_A && e.key <= Qt.Key_Z) k = String.fromCharCode(e.key)
                        else if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9) k = String.fromCharCode(e.key)
                        else if (e.key >= Qt.Key_F1 && e.key <= Qt.Key_F24) k = "F" + (e.key - Qt.Key_F1 + 1)
                        else if (named[e.key]) k = named[e.key]
                        if (!k) return
                        const m = e.modifiers
                        if (m & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier | Qt.MetaModifier))
                            ed.mods = { Win: !!(m & Qt.MetaModifier), Ctrl: !!(m & Qt.ControlModifier), Alt: !!(m & Qt.AltModifier), Shift: !!(m & Qt.ShiftModifier) }
                        ed.key = k
                        e.accepted = true
                    }
                }
                T {
                    width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 12
                    visible: text !== ""
                    color: ed.plain || ed.clash ? M3.error : M3.inkDim
                    text: !ed.key ? "" : ed.plain ? I18n.t("Add Win, Ctrl or Alt to keep typing in your apps.")
                        : ed.clash === "Unsupported shortcut." ? I18n.t(ed.clash)
                        : ed.clash ? I18n.t("Already used by %1. Choose another shortcut.", I18n.t(ed.clash))
                        : ed.replacesSnipping ? I18n.t("Win + Shift + S will open Capture instead of Snipping Tool while PonieShell is running.")
                        : I18n.t("Free to use.")
                }
                Item {
                    width: parent.width; height: 40
                    Row {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Btn { text: I18n.t("Default"); variant: "text"
                            visible: !!page.editing && page.bindings[page.editing.key] !== page.editing.default
                            onClicked: page.save(page.editing, page.editing.default) }
                        Btn { text: I18n.t("Off"); variant: "text"; visible: !!page.editing && !!page.bindings[page.editing.key]
                            onClicked: page.save(page.editing, "") }
                    }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Btn { text: I18n.t("Cancel"); variant: "text"; onClicked: page.editing = null }
                        Btn { objectName: "saveShortcut"; text: I18n.t("Save"); variant: "filled"
                            enabled: !!ed.key && !ed.plain && !ed.clash; opacity: enabled ? 1 : 0.5
                            onClicked: page.save(page.editing, ed.shortcut) }
                    }
                }
            }
        }
    }
}
