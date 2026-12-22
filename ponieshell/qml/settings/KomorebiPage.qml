import QtQuick

// HyprlandPage.qml niriKeys and rice-niri gap conversion @ f311fd2.
Item {
    id: page
    readonly property var live: SettingsBackend.layoutInfo || ({})
    readonly property var config: SettingsBackend.tools
    readonly property int inner: config.gaps?.inner ?? live.inner ?? 5
    readonly property int outer: config.gaps?.outer ?? live.outer ?? 5
    function save(k, v) { SettingsBackend.saveTool(k, JSON.stringify(v)) }
    function option(k, fallback) { return config[k] ?? live[k] ?? fallback }
    property int tab: 0
    function trw(en, vi) { return I18n.lang === "vi" ? vi : I18n.t(en) }
    readonly property var tabs: [trw("Workspaces","Không gian làm việc"), I18n.t("Layout"), I18n.t("Borders"), I18n.t("Border colors"), I18n.t("Stack tabs"), I18n.t("Motion")]
    readonly property var comps: [workspacesC, layoutC, bordersC, colorsC, stackC, motionC]
    property int slot: 1
    property bool failedSave: false
    ProfileSection { id: profile; name: "settings_app" }
    readonly property var rules: profile.data.komorebiWorkspaces || ({})
    readonly property string slotKey: slot ? String(slot) : "default"
    readonly property bool pinned: slot > 0 && rules[slotKey] !== undefined
    readonly property bool fallback: live.protocol !== undefined && live.protocol !== 1
    readonly property string owner: slot > 0 ? live.customNames?.[slot-1] || "" : ""
    readonly property bool editable: !fallback && !owner && !ShellConfig.profiles?.switching
    readonly property var rule: {
        const stored = rules[slotKey] ?? rules["default"] ?? {}
        // A partially specified pin inherits the same field defaults as the WM.
        return {layout:layouts.includes(stored.layout) ? stored.layout : "Scrolling",
            columns:Number.isInteger(stored.columns) && stored.columns>=1 && stored.columns<=8 ? stored.columns : 2,
            align:["Left","Center","Right"].includes(stored.align) ? stored.align : "Left",
            insert:["Left","Focused","Right"].includes(stored.insert) ? stored.insert : "Focused"}
    }
    readonly property var layouts: ["Scrolling","Floating","BSP","Grid","Columns","Rows","VerticalStack","HorizontalStack","RightMainVerticalStack","UltrawideVerticalStack"]
    property var undoState: null
    property bool expired: false
    function undoRule() {
        const item = undoState
        if (!item || item.slot !== slot || !editable) return
        undoState = null
        expired = !SettingsBackend.editWorkspace(slotKey, JSON.stringify(item.after), JSON.stringify(item.previous))
        if (!expired) refreshTimer.restart()
    }
    onSlotChanged: { undoState = null; expired = false; failedSave = false }
    onRulesChanged: {
        if (undoState && JSON.stringify(rules[slotKey] ?? null) !== JSON.stringify(undoState.after)) {
            undoState = null
            expired = true
        }
    }
    Connections {
        target: ShellConfig.profiles
        function onSwitchingChanged() {
            if (ShellConfig.profiles.switching) {
                page.undoState = null
                page.expired = false
                page.failedSave = false
            } else SettingsBackend.refreshLayout()
        }
    }
    function commitRule(patch) {
        if (!editable && !(owner && pinned && patch === null && !fallback && !ShellConfig.profiles?.switching)) return
        const before = rules[slotKey] ?? null
        const after = patch === null ? null : Object.assign({},rule,patch)
        undoState = null
        expired = false
        failedSave = !SettingsBackend.editWorkspace(slotKey, JSON.stringify(before), JSON.stringify(after))
        if (!failedSave) {
            if (editable && !profile.data.workspaceRuleError) undoState = {slot:slot,previous:before,after:after}
            refreshTimer.restart()
        }
    }
    Timer { id: refreshTimer; interval: 450; onTriggered: SettingsBackend.refreshLayout() }
    Component.onCompleted: SettingsBackend.refreshLayout()
    readonly property color previewBorder: M3.lift(page.option("border_single","#7FC8FF") || "#7FC8FF", 0.63)
    component Action: Rectangle {
        id: action
        property string label
        property bool selected: false
        property color fill: "transparent"
        readonly property color foreground: selected ? M3.inkPrimary : M3.ink
        signal clicked()
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: if (enabled) clicked()
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        color: selected ? M3.primary
             : mouse.pressed ? M3.primaryContainer
             : mouse.containsMouse ? M3.surfaceHighest : fill
        radius: M3.sq ? 0 : M3.rS
        opacity: enabled ? 1 : .35
        border.width: activeFocus ? 1 : 0
        border.color: selected ? M3.inkPrimary : M3.primary
        Behavior on color { enabled: Prefs.animate; ColorAnimation { duration: M3.d(110) } }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.clicked()
        }
    }
    component Counter: Rectangle {
        id: counter
        required property int count
        required property int limit
        required property string value
        required property string label
        signal change(int n)
        width: Math.round(166 * Math.max(1, Prefs.textScale))
        height: 38
        color: M3.surfaceHigh
        radius: M3.sq ? 0 : height/2
        T { id: number; anchors.centerIn: parent; text: counter.value; font.pixelSize: 14; font.weight: Font.DemiBold }
        Repeater {
            model: [-1,1]
            delegate: Action {
                required property int modelData
                x: modelData < 0 ? 2 : counter.width-36
                y: 2; width: 34; height: 34; radius: M3.sq ? 0 : 17
                label: (modelData < 0 ? page.trw("Decrease ","Giảm ") : page.trw("Increase ","Tăng ")) + counter.label
                enabled: modelData < 0 ? counter.count > 1 : counter.count < counter.limit
                T { anchors.centerIn: parent; text: parent.modelData < 0 ? "−" : "+"; font.pixelSize: 20; scaled: false }
                onClicked: counter.change(counter.count+modelData)
            }
        }
    }
    // Seg uses a wider selected button. Keep the same styling here but
    // reserve equal widths so changing the selection never moves a target.
    component Choices: Rectangle {
        id: choices
        readonly property bool joinable: true
        required property var options
        required property var values
        required property string current
        required property string label
        property bool lastRow: false
        signal choose(string value)
        width: parent.width
        color: M3.surfaceC
        topLeftRadius: M3.sq ? 0 : M3.rRowIn
        topRightRadius: topLeftRadius
        bottomLeftRadius: M3.sq ? 0 : lastRow ? M3.rRowOut : M3.rRowIn
        bottomRightRadius: bottomLeftRadius
        Column {
            x: 18; width: parent.width-36
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9
            T { text: choices.label; font.pixelSize: 14; font.weight: Font.Medium }
            Row {
                width: parent.width; spacing: 2
                Repeater {
                    model: choices.values
                    delegate: Action {
                        required property string modelData
                        required property int index
                        label: choices.label + " " + choices.options[index]
                        selected: choices.current === modelData
                        width: (parent.width-4)/3; height: Math.max(36,Math.round(32*Prefs.textScale))
                        radius: M3.sq ? 0 : selected ? height/2 : 10
                        fill: M3.surfaceHigh
                        Accessible.checkable: true
                        Accessible.checked: selected
                        onClicked: if (!selected) choices.choose(modelData)
                        Row {
                            anchors.centerIn: parent; spacing: 5
                            Icon {
                                visible: parent.parent.selected && optionText.implicitWidth+34 < parent.parent.width
                                anchors.verticalCenter: parent.verticalCenter
                                name: "check"; glyph: "\uf00c"; size: 14; color: M3.inkPrimary
                            }
                            T {
                                id: optionText
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth,parent.parent.width-10)
                                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10
                                text: choices.options[parent.parent.index]; color: parent.parent.foreground
                                font.pixelSize: 13; font.weight: parent.parent.selected ? Font.DemiBold : Font.Normal
                            }
                        }
                    }
                }
            }
        }
    }
    Flow {
        id: tabsFlow
        x: 24; y: 4; width: parent.width-48
        spacing: 6
        Repeater {
            model: page.tabs
            delegate: Action {
                required property string modelData
                required property int index
                label: modelData
                selected: page.tab === index
                width: tabText.implicitWidth+24; height: Math.max(30,Math.round(26*Prefs.textScale))
                fill: M3.surfaceHigh
                radius: M3.sq ? 0 : 9
                T {
                    id: tabText
                    anchors.centerIn: parent
                    text: parent.label
                    font.pixelSize: 12
                    color: parent.foreground
                }
                onClicked: page.tab = index
            }
        }
    }
    PageScroll {
        id: scroll
        anchors.fill: parent
        anchors.topMargin: tabsFlow.y + tabsFlow.height + 10
        SectionTitle {
            visible: page.tab !== 0 || page.failedSave || page.fallback || !!page.live.pendingLayout || !!profile.data.workspaceRuleError || !!page.live.offline || !!SettingsBackend.toolError
            text: "Komorebi"
            sub: page.failedSave ? page.trw("Could not save the workspace settings","Không lưu được thiết lập workspace")
                : page.fallback ? page.trw("Connected WM lacks Ponie protocol 1. Pinning and checked actions are unavailable.","WM hiện tại không hỗ trợ giao thức Ponie 1. Chức năng ghim và lệnh kiểm tra đích đã tắt.")
                : profile.data.workspaceRuleError ? profile.data.workspaceRuleError
                : page.live.pendingLayout ? page.trw("Komorebi has not applied the saved layout yet.","Komorebi chưa áp dụng bố cục đã lưu.")
                : SettingsBackend.toolError ? I18n.t(SettingsBackend.toolError)
                : page.live.offline ? I18n.t("Komorebi did not respond")
                : page.live.inner === undefined ? I18n.t("Loading…")
                : page.trw("Changes are saved automatically.","Thay đổi được lưu tự động.")
        }
        Btn {
            visible: page.tab !== 0 || page.fallback || !!page.live.offline || !!page.live.pendingLayout || !!SettingsBackend.toolError
            readonly property bool retry: !!page.live.pendingLayout && !page.fallback
            text: retry ? page.trw("Apply saved layout","Áp dụng bố cục đã lưu") : I18n.t("Refresh")
            sym: "refresh"
            onClicked: retry ? page.save("retryLayout", {}) : SettingsBackend.refreshLayout()
        }
        Loader {
            id: contentLoader
            width: parent.width
            active: page.tab === 0 || (page.live.inner !== undefined && !page.live.offline)
            sourceComponent: page.comps[page.tab]
            onSourceComponentChanged: scroll.body.contentY = 0
            onLoaded: tabFade.restart()
            transform: Translate { id: tabOffset }
            ParallelAnimation {
                id: tabFade
                NumberAnimation { target: contentLoader; property: "opacity"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic }
                NumberAnimation { target: tabOffset; property: "y"; from: 14; to: 0; duration: 280; easing.type: Easing.OutCubic }
            }
        }
    }
    Component {
        id: workspacesC
        Column {
            id: ws
            spacing: 16
            property bool choosingSlot: false
            property bool choosingLayout: false
            property int samples: 2
            // Consecutive opens focus the last sample. Clicking an older tile
            // changes only this preview, never the desktop's actual focus.
            property int sampleFocus: -1
            readonly property int prior: sampleFocus >= 0 ? Math.min(sampleFocus,samples-2) : samples-2
            onSamplesChanged: sampleFocus = -1
            property int hoveredLayout: -1
            readonly property int previewMode: choosingLayout && hoveredLayout >= 0 ? hoveredLayout : mode
            onChoosingLayoutChanged: hoveredLayout = -1
            readonly property bool strip: page.rule.layout === "Scrolling"
            readonly property bool wide: width >= 780 * Math.max(1,Prefs.textScale*.91)
            readonly property var layouts: page.layouts
            readonly property var labels: ["Scrolling","Floating","BSP",page.trw("Grid","Lưới"),page.trw("Columns","Cột"),page.trw("Rows","Hàng"),page.trw("Vertical stack","Chồng dọc"),page.trw("Horizontal stack","Chồng ngang"),page.trw("Main on right","Chính bên phải"),page.trw("Ultrawide","Siêu rộng")]
            readonly property int mode: Math.max(0,layouts.indexOf(page.rule.layout))
            readonly property string title: page.slot ? "Workspace "+page.slot : page.trw("Defaults","Mặc định")
            readonly property string defaultsLabel: page.trw("All unpinned workspaces","Các workspace chưa ghim")
            property int lastSlot: 1
            function selectSlot(n) {
                if (page.slot > 0) lastSlot = page.slot
                page.slot = n
                choosingSlot = false
                choosingLayout = false
                scope.forceActiveFocus()
            }
            function selectLayout(n) {
                if (mode !== n) page.commitRule({layout:layouts[n]})
                choosingLayout = false
                layoutButton.forceActiveFocus()
            }
            Keys.onEscapePressed: event => {
                if (choosingLayout) { choosingLayout = false; layoutButton.forceActiveFocus() }
                else if (choosingSlot) { choosingSlot = false; scope.forceActiveFocus() }
                else event.accepted = false
            }

            // Coordinates are also used for the miniatures in the layout picker.
            readonly property var diagrams: [
                [[0,0,.32,1],[.34,0,.32,1],[.68,0,.32,1]],
                [[.05,.04,.57,.65],[.42,.33,.54,.63]],
                [[0,0,.5,1],[.5,0,.5,.5],[.5,.5,.25,.5],[.75,.5,.25,.5]],
                [[0,0,.5,.5],[.5,0,.5,.5],[0,.5,.5,.5],[.5,.5,.5,.5]],
                [[0,0,.5,1],[.5,0,.5,1]],
                [[0,0,1,.5],[0,.5,1,.5]],
                [[0,0,.55,1],[.55,0,.45,.5],[.55,.5,.45,.5]],
                [[0,0,1,.55],[0,.55,.5,.45],[.5,.55,.5,.45]],
                [[.45,0,.55,1],[0,0,.45,.5],[0,.5,.45,.5]],
                [[.26,0,.48,1],[0,0,.26,1],[.74,0,.26,.5],[.74,.5,.26,.5]]
            ]
            component Diagram: Item {
                id: diagram
                required property int mode
                required property color tint
                width: 38; height: 24
                Repeater {
                    model: ws.diagrams[diagram.mode]
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        x: modelData[0]*diagram.width+1; y: modelData[1]*diagram.height+1
                        width: modelData[2]*diagram.width-2; height: modelData[3]*diagram.height-2
                        radius: M3.sq ? 0 : 2
                        color: M3.mix(M3.surfaceLow,diagram.tint,index ? .38 : .92)
                        border.color: diagram.tint
                    }
                }
            }

            function pinHint() {
                if (page.owner) return page.trw("Layout managed by ","Bố cục do ")+page.owner+page.trw(""," quản lý")
                if (!page.slot) return defaultsLabel
                if (!page.pinned) return page.trw("Uses defaults. Editing pins this number.","Dùng mặc định. Chỉnh sửa sẽ ghim số này.")
                if (page.slot === 1) return page.trw("Pinned even when empty.","Giữ số workspace ngay cả khi trống.")
                return page.trw("Pinned. Empty gaps are hidden.","Đã ghim. Các ô trống ở giữa sẽ tự ẩn.")
            }
            Item {
                width: parent.width; height: Math.ceil(56*Prefs.textScale)
                Rectangle {
                    x: 4; anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: 44; radius: M3.sq ? 0 : 22
                    color: M3.secondaryContainer
                    Icon { anchors.centerIn: parent; name: "dashboard"; glyph: "\uf009"; size: 21; color: M3.inkSecondaryC }
                }
                Action {
                    id: scope
                    x: 54; y: 0; height: parent.height
                    width: Math.max(210, parent.width-x-quick.width-pin.width-16)
                    label: page.trw("Choose workspace","Chọn workspace")+" · "+ws.title
                    onClicked: {
                        forceActiveFocus()
                        ws.choosingLayout = false
                        ws.choosingSlot = !ws.choosingSlot
                    }
                    Column {
                        x: 8; width: parent.width-16; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                        Row {
                            spacing: 8
                            T { text: ws.title; font.pixelSize: 19; kind: "title"; font.weight: Font.DemiBold }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "expand_more"; glyph: "\uf107"; color: M3.primary; size: 18
                                rotation: ws.choosingSlot ? 180 : 0
                            }
                        }
                        T {
                            width: parent.width; font.pixelSize: 12; kind: "reading"; color: M3.inkDim
                            maximumLineCount: 2; elide: Text.ElideRight
                            wrapMode: Text.WordWrap
                            text: ws.pinHint()
                        }
                    }
                }
                Btn {
                    id: quick
                    anchors.right: pin.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                    variant: "text"
                    text: page.slot ? page.trw("Defaults","Mặc định") : "Workspace "+ws.lastSlot
                    onClicked: ws.selectSlot(page.slot ? 0 : ws.lastSlot)
                }
                Btn {
                    id: pin
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    enabled: !page.fallback && (page.owner ? page.pinned : page.editable && (!!page.slot || page.rules["default"] !== undefined))
                    opacity: enabled ? 1 : .4
                    sym: page.slot ? "push_pin" : "restart_alt"; icon: page.slot ? "\uf08d" : "\uf2f9"
                    text: !page.slot ? page.trw("Reset","Đặt lại") : page.pinned ? page.trw("Unpin","Bỏ ghim") : page.trw("Pin","Ghim")
                    onClicked: { ws.choosingSlot = false; page.commitRule(page.slot && !page.pinned ? {} : null) }
                }
            }
            Item {
                id: editor
                width: parent.width
                height: ws.wide ? form.height : preview.height+16+form.height
                Rectangle {
                    id: slotPicker
                    z: 2; visible: ws.choosingSlot
                    width: parent.width; height: form.height
                    radius: M3.sq ? 0 : M3.rRowOut; color: M3.surfaceC
                    Column {
                        id: slotList
                        x: 14; y: 14; width: parent.width-28; spacing: 6
                        Action {
                            width: parent.width; height: 40
                            selected: page.slot === 0
                            label: page.trw("Defaults","Mặc định")
                            onClicked: ws.selectSlot(0)
                            T { x: 12; anchors.verticalCenter: parent.verticalCenter; text: parent.label; color: parent.foreground; font.weight: Font.DemiBold }
                            T { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: ws.defaultsLabel; font.pixelSize: 12; color: parent.selected ? M3.inkPrimary : M3.inkDim }
                        }
                        Grid {
                            width: parent.width; columns: 5; spacing: 5
                            Repeater {
                                model: 20
                                delegate: Action {
                                    required property int index
                                    width: (parent.width+5)/parent.columns-5; height: Math.floor((slotPicker.height-89)/4)
                                    selected: page.slot === index+1
                                    fill: M3.surfaceHigh
                                    label: "Workspace "+(index+1)
                                    onClicked: ws.selectSlot(index+1)
                                    readonly property var custom: page.rules[String(index+1)]
                                    readonly property string owner: page.live.customNames?.[index] || ""
                                    Column {
                                        anchors.centerIn: parent; spacing: 3; width: parent.width-8
                                        T { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.index+1; color: parent.parent.foreground; font.weight: Font.DemiBold }
                                        T {
                                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                                            visible: !!parent.parent.custom || !!parent.parent.owner
                                            color: parent.parent.selected ? M3.inkPrimary : M3.inkDim
                                            font.pixelSize: 12; minimumPixelSize: 10; fontSizeMode: Text.HorizontalFit
                                            elide: Text.ElideRight
                                            text: parent.parent.owner || ws.labels[ws.layouts.indexOf(parent.parent.custom?.layout ?? "Scrolling")] || ""
                                        }
                                    }
                                    Rectangle { visible: !!page.rules[String(parent.index+1)]; x: parent.width-11; y: 6; width: 5; height: 5; radius: 3; color: parent.selected ? M3.inkPrimary : M3.primary }
                                }
                            }
                        }
                    }
                }
                Column {
                    id: form
                    enabled: page.editable
                    opacity: enabled ? 1 : .55
                    visible: !ws.choosingSlot
                    anchors.right: parent.right
                    y: ws.wide ? 0 : preview.height+16
                    width: ws.wide ? Math.round(editor.width*.51) : editor.width
                    spacing: M3.rowGap
                    // The two-column gallery, Scrolling and every other mode
                    // share one slot. Size it without consulting the chosen mode.
                    readonly property int galleryRows: Math.ceil(ws.layouts.length/2)
                    readonly property int cellHeight: Math.ceil(52*Math.max(1,Prefs.textScale*.93))
                    readonly property int bodyHeight: galleryRows*(cellHeight+M3.rowGap)-M3.rowGap
                    readonly property int choiceHeight: Math.floor((bodyHeight-72-2*M3.rowGap)/2)
                    height: layoutHeader.height+spacing+bodyHeight
                    SettingRow {
                        id: layoutHeader
                        cardHeight: 68
                        label: page.trw("Layout","Bố cục")
                        reserved: layoutButton.width+16
                        Action {
                            id: layoutButton
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right; anchors.rightMargin: 16
                            width: Math.min(parent.width*.68, Math.ceil(216*Math.max(1,Prefs.textScale)))
                            height: 40; radius: M3.sq ? 0 : 20
                            fill: M3.secondaryContainer
                            label: ws.labels[ws.mode]
                            onClicked: {
                                forceActiveFocus()
                                ws.choosingLayout = !ws.choosingLayout
                            }
                            Diagram { anchors.verticalCenter: parent.verticalCenter; x: 15; width: 28; height: 20; mode: ws.mode; tint: M3.inkSecondaryC }
                            T {
                                anchors.verticalCenter: parent.verticalCenter; x: 52; width: parent.width-89
                                text: parent.label; font.pixelSize: 13; font.weight: Font.Medium
                                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: 14
                                name: "expand_more"; glyph: "\uf107"; size: 16; rotation: ws.choosingLayout ? 180 : 0
                            }
                        }
                    }
                    Grid {
                        readonly property bool joinable: true
                        visible: ws.choosingLayout
                        width: parent.width; columns: 2; spacing: M3.rowGap
                        Repeater {
                            model: ws.layouts
                            delegate: Action {
                                required property int index
                                width: (form.width-M3.rowGap)/2; height: form.cellHeight
                                selected: ws.mode === index; label: ws.labels[index]
                                HoverHandler {
                                    onHoveredChanged: {
                                        if (hovered) ws.hoveredLayout = parent.index
                                        else if (ws.hoveredLayout === parent.index) ws.hoveredLayout = -1
                                    }
                                }
                                fill: M3.surfaceC
                                radius: M3.sq ? 0 : M3.rRowIn
                                bottomLeftRadius: M3.sq ? 0 : index===ws.layouts.length-2 ? M3.rRowOut : radius
                                bottomRightRadius: M3.sq ? 0 : index===ws.layouts.length-1 ? M3.rRowOut : radius
                                Diagram { anchors.verticalCenter: parent.verticalCenter; x: 10; width: 30; height: 22; mode: parent.index; tint: parent.selected ? M3.inkPrimary : M3.inkDim }
                                T {
                                    x: 50; width: parent.width-54; anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: 13; minimumPixelSize: 10; fontSizeMode: Text.HorizontalFit
                                    text: parent.label; color: parent.foreground
                                }
                                onClicked: ws.selectLayout(index)
                            }
                        }
                    }
                    SettingRow {
                        visible: ws.strip && !ws.choosingLayout
                        label: page.trw("Window width","Độ rộng cửa sổ")
                        desc: "≈ "+Math.round(100/page.rule.columns)+"% "+page.trw("per window","mỗi cửa sổ")
                        reserved: columns.width+16
                        cardHeight: form.bodyHeight-2*(form.choiceHeight+M3.rowGap)
                        Counter {
                            id: columns
                            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                            label: page.trw("columns","số cột")
                            count: page.rule.columns; limit: 8
                            value: count+(I18n.lang==="vi" ? " cột" : count===1 ? " column" : " columns")
                            onChange: n => page.commitRule({columns:n})
                        }
                    }
                    Choices {
                        visible: ws.strip && !ws.choosingLayout
                        height: form.choiceHeight
                        label: page.trw("Group alignment","Căn nhóm cửa sổ")
                        values: ["Left","Center","Right"]; current: page.rule.align
                        options: [page.trw("Left","Trái"),page.trw("Center","Giữa"),page.trw("Right","Phải")]
                        onChoose: v => page.commitRule({align:v})
                    }
                    Choices {
                        visible: ws.strip && !ws.choosingLayout
                        height: form.choiceHeight; lastRow: true
                        label: page.trw("Open new windows","Mở cửa sổ mới")
                        values: ["Left","Focused","Right"]; current: page.rule.insert
                        options: [page.trw("Far left","Sát trái"),page.trw("After active","Sau ô chọn"),page.trw("Far right","Sát phải")]
                        onChoose: v => page.commitRule({insert:v})
                    }
                    Rectangle {
                        visible: !ws.strip && !ws.choosingLayout
                        width: parent.width; height: form.bodyHeight
                        readonly property bool joinable: true
                        color: M3.surfaceC
                        topLeftRadius: M3.sq ? 0 : M3.rRowIn; topRightRadius: topLeftRadius
                        bottomLeftRadius: M3.sq ? 0 : M3.rRowOut; bottomRightRadius: bottomLeftRadius
                        Column {
                            width: parent.width-60; spacing: 14; anchors.centerIn: parent
                            Diagram { anchors.horizontalCenter: parent.horizontalCenter; width: 78; height: 52; mode: ws.mode; tint: M3.primary }
                            T {
                                width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.25
                                horizontalAlignment: Text.AlignHCenter
                                color: M3.inkDim; kind: "reading"; font.pixelSize: 14
                                text: [
                                    "",page.trw("Move and resize each window freely.","Tự do di chuyển và thay đổi kích thước từng cửa sổ."),
                                    page.trw("Split the remaining space in two for each new window.","Chia đôi phần còn lại mỗi khi mở cửa sổ mới."),
                                    page.trw("Arrange windows in an even grid.","Xếp cửa sổ thành các ô đều nhau."),
                                    page.trw("Place windows side by side in equal columns.","Xếp cửa sổ cạnh nhau theo cột đều nhau."),
                                    page.trw("Stack windows in equal rows.","Xếp cửa sổ theo hàng đều nhau."),
                                    page.trw("Keep the main window on the left and stack the rest on the right.","Đặt cửa sổ chính bên trái, xếp các cửa sổ còn lại bên phải."),
                                    page.trw("Keep the main window above the others.","Đặt cửa sổ chính phía trên các cửa sổ khác."),
                                    page.trw("Keep the main window on the right and stack the rest on the left.","Đặt cửa sổ chính bên phải, xếp các cửa sổ còn lại bên trái."),
                                    page.trw("Keep the main window in the middle with windows on both sides.","Đặt cửa sổ chính ở giữa và các cửa sổ khác ở hai bên.")
                                ][ws.mode]
                            }
                        }
                    }
                }
                Rectangle {
                    id: preview
                    visible: !ws.choosingSlot
                    readonly property bool strip: ws.previewMode === 0
                    width: ws.wide ? editor.width-form.width-16 : editor.width
                    height: ws.wide ? form.height : 264
                    color: M3.surfaceC; radius: M3.sq ? 0 : M3.rRowOut
                    T {
                        x: 20; y: 36-height/2
                        font.pixelSize: 15; font.weight: Font.DemiBold
                        text: ws.choosingLayout && !preview.strip ? ws.labels[ws.previewMode] : page.trw("Preview","Xem trước")
                    }
                    Counter {
                        id: sampleCount
                        visible: preview.strip
                        anchors.right: parent.right; anchors.rightMargin: 18; y: 17
                        count: ws.samples; limit: 9
                        label: page.trw("preview windows","số cửa sổ mẫu")
                        value: count+(I18n.lang==="vi" ? " ứng dụng" : count===1 ? " app" : " apps")
                        onChange: n => ws.samples = n
                    }
                    Rectangle {
                        id: screenFrame
                        x: 18; y: 70; width: parent.width-36; height: parent.height-122
                        radius: M3.sq ? 0 : M3.rS
                        color: M3.surfaceLowest
                        border.color: M3.alpha(M3.ink,.16)
                        Canvas {
                            anchors.fill: parent; anchors.margins: 4
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                const c=getContext("2d"), w=width, h=height
                                c.clearRect(0,0,w,h)
                                const sky=c.createLinearGradient(0,0,0,h)
                                sky.addColorStop(0,"#14203b")
                                sky.addColorStop(.64,"#657bb0")
                                sky.addColorStop(1,"#cf9f9f")
                                c.fillStyle=sky
                                c.beginPath(); c.roundedRect(0,0,w,h,M3.sq?0:7,M3.sq?0:7); c.fill()
                                c.save(); c.clip()
                                c.fillStyle="#fff1cc"
                                c.beginPath(); c.arc(w*.88,h*.23,Math.min(w,h)*.057,0,2*Math.PI); c.fill()
                                c.fillStyle="rgba(255,255,255,.54)"
                                for (let i=0;i<64;i++) c.fillRect((i*79%109)/109*w,(i*i*43%127)/127*h*.62,1.2,1.2)
                                for (let j=0;j<3;j++) {
                                    c.fillStyle=["#384a78","#24355a","#14213f"][j]
                                    c.beginPath(); c.moveTo(0,h)
                                    for (let k=0;k<=60;k++) {
                                        const t=k/60
                                        c.lineTo(w*t,h*(.61+.14*j+.12*Math.sin(t*6+j*2)+.04*Math.sin(t*18+j*3)+.016*Math.cos(t*71)))
                                    }
                                    c.lineTo(w,h); c.closePath(); c.fill()
                                }
                                c.restore()
                            }
                        }
                        Item {
                            id: desk
                            x: 9; y: 9; width: parent.width-18; height: parent.height-18; clip: true
                            readonly property real unit: width/page.rule.columns
                            readonly property real room: width - ws.samples*unit
                            readonly property real start: room < 0 ? (page.rule.insert==="Left" ? 0
                                : page.rule.insert==="Focused" ? Math.min(0, width-(ws.prior+2)*unit) : room)
                                : room*(page.rule.align==="Center" ? .5 : page.rule.align==="Right" ? 1 : 0)
                            Repeater {
                                model: preview.strip ? ws.samples : ws.diagrams[ws.previewMode].length
                                delegate: Rectangle {
                                    id: tile
                                    required property int index
                                    readonly property var box: ws.diagrams[ws.previewMode][index] || [0,0,1,1]
                                    readonly property bool latest: preview.strip ? index===ws.samples-1 : index===(ws.previewMode===1?1:0)
                                    readonly property bool leftEdge: page.rule.insert==="Left"
                                    readonly property bool afterActive: preview.strip && page.rule.insert==="Focused" && ws.samples>1
                                    readonly property bool prior: afterActive && index===ws.prior
                                    readonly property int rank: leftEdge ? ws.samples-1-index : afterActive ? (latest ? ws.prior+1 : index<=ws.prior ? index : index+1) : index
                                    TapHandler {
                                        enabled: tile.afterActive && !tile.latest
                                        onTapped: ws.sampleFocus = tile.index
                                    }
                                    HoverHandler {
                                        enabled: tile.afterActive && !tile.latest
                                        cursorShape: Qt.PointingHandCursor
                                    }
                                    x: Math.round(preview.strip ? desk.start+rank*desk.unit : box[0]*desk.width)+3
                                    y: preview.strip ? 3 : Math.round(box[1]*desk.height)+3
                                    width: Math.max(4,Math.round(preview.strip ? desk.unit : box[2]*desk.width)-6)
                                    height: Math.max(4,Math.round(preview.strip ? desk.height : box[3]*desk.height)-6)
                                    radius: M3.sq ? 0 : 6
                                    border.width: latest || prior ? 2 : 1
                                    border.color: latest ? page.previewBorder : prior ? "#f4c984" : "#97A4B9"
                                    color: latest ? "#172537" : "#1c2230"
                                    clip: true
                                    Behavior on x { enabled: Prefs.animate; NumberAnimation { duration: M3.d(220); easing.type: Easing.OutCubic } }
                                    Behavior on width { enabled: Prefs.animate; NumberAnimation { duration: M3.d(220); easing.type: Easing.OutCubic } }
                                    Row {
                                        x: 8; y: 9; spacing: 3
                                        Repeater {
                                            model: 3
                                            Rectangle { width: 4; height: 4; radius: 2; color: tile.latest ? page.previewBorder : "#8795ac" }
                                        }
                                    }
                                    Rectangle { x: 5; y: 20; width: parent.width-10; height: 1; color: "#344054" }
                                    readonly property bool showPage: index%2===0 && height>96 && width>72
                                    Column {
                                        visible: tile.showPage
                                        x: 9; y: 30; width: parent.width-18; spacing: 8
                                        Rectangle {
                                            width: parent.width; height: Math.max(36,Math.round(tile.height*.29))
                                            radius: 3
                                            gradient: Gradient {
                                                GradientStop { position: 0; color: tile.latest ? "#45698b" : "#474c6f" }
                                                GradientStop { position: 1; color: tile.latest ? "#284462" : "#32354f" }
                                            }
                                            Rectangle { x: 8; y: parent.height*.62; width: parent.width*.47; height: 5; radius: 2; color: "#9baec9" }
                                            Rectangle { x: 8; y: parent.height*.62+9; width: parent.width*.27; height: 3; radius: 2; color: "#7288a5" }
                                        }
                                        Repeater {
                                            model: Math.min(4,Math.max(0,Math.floor((tile.height*.71-34)/28)))
                                            delegate: Row {
                                                required property int index
                                                width: parent.width; spacing: 7
                                                Rectangle { width: 20; height: 20; radius: 4; color: ["#555882","#39576a","#4c617f","#354b5b"][parent.index] }
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                                    Rectangle { width: (tile.width-45)*.68; height: 4; radius: 2; color: "#8191ac" }
                                                    Rectangle { width: (tile.width-45)*.43; height: 3; radius: 2; color: "#465268" }
                                                }
                                            }
                                        }
                                    }
                                    Column {
                                        visible: !tile.showPage && parent.height>64 && parent.width>35
                                        x: 9; y: 30; width: parent.width-18; spacing: 6
                                        Repeater {
                                            model: Math.max(0,Math.floor((tile.height-40)/10))
                                            delegate: Rectangle {
                                                required property int index
                                                readonly property bool indent: (index+tile.index*2)%5 > 1
                                                x: indent ? parent.width*.14 : 0
                                                width: parent.width*(.24+((index*5+tile.index)%7)*.08)
                                                height: 4; radius: 2
                                                color: M3.alpha(tile.latest ? page.previewBorder : "#c3cfe2",indent ? .23 : .49)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Row {
                        visible: preview.strip && page.rule.insert==="Focused" && ws.samples>1
                        anchors.right: parent.right; anchors.rightMargin: 20; y: parent.height-26-height/2; spacing: 7
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 12; height: 10; radius: 2; color: "transparent"; border.width: 2; border.color: "#f4c984" }
                        T { text: page.trw("After #","Sau ô ")+(ws.prior+1); color: M3.inkDim; font.pixelSize: 12 }
                    }
                    Row {
                        x: 20; y: parent.height-26-height/2; spacing: 8
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 12; height: 10; radius: 2; color: "transparent"; border.width: 2; border.color: page.previewBorder }
                        T {
                            anchors.verticalCenter: parent.verticalCenter
                            text: preview.strip ? page.trw("Newest window","Cửa sổ mới nhất") : page.trw("Active window","Cửa sổ đang chọn")
                            color: M3.inkDim; font.pixelSize: 12
                        }
                    }
                    T {
                        anchors.right: parent.right; anchors.rightMargin: 20; y: parent.height-26-height/2
                        visible: preview.strip && ws.samples>page.rule.columns && page.rule.insert!=="Focused"
                        text: page.trw("Scrolls horizontally","Cuộn ngang"); color: page.previewBorder; font.pixelSize: 12
                    }
                }
            }
            Row {
                opacity: page.undoState !== null || page.expired ? 1 : 0
                enabled: page.undoState !== null && page.editable
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; glyph: "\uf00c"; size: 16; color: M3.primary }
                T { anchors.verticalCenter: parent.verticalCenter; text: page.expired ? page.trw("Workspace changed. Undo expired.","Workspace đã đổi. Không thể hoàn tác.") : page.trw("Changes saved","Đã lưu thay đổi"); font.pixelSize: 13; color: M3.inkDim }
                Action {
                    opacity: page.expired ? 0 : 1
                    width: undoLabel.implicitWidth+20; height: 34
                    label: page.trw("Undo","Hoàn tác")
                    T { id: undoLabel; anchors.centerIn: parent; text: parent.label; color: M3.primary; font.weight: Font.Medium; font.pixelSize: 13 }
                    onClicked: page.undoRule()
                }
            }
        }
    }
    Component {
        id: layoutC
        Column {
            spacing: 12
            SectionTitle { text: I18n.t("Layout") }
            SliderRow {
                visible: !!page.live.target
                label: page.trw("Temporary columns","Số cột tạm thời")
                desc: "Workspace " + ((page.live.target?.workspace ?? 0) + 1) + " · " + page.trw("This session","Phiên này")
                from: 1; to: 8; step: 1; value: page.live.target?.columns ?? 3
                onCommitted: v => page.save("columns", {count:v, target:page.live.target})
            }
            SliderRow {
                label: I18n.t("Resize step"); desc: I18n.t("Win + − / = and Win + Shift + − / =")
                from: 1; to: 500; step: 1; unit: " px"; value: page.option("resizeDelta",100); dflt: 100
                onCommitted: v => page.save("resizeDelta",v)
            }
            ToggleRow {
                label: I18n.t("Mouse follows focus"); desc: I18n.t("Move the pointer to the newly focused window")
                checked: page.option("mouseFollowsFocus",false); dflt: false
                onToggled: v => page.save("mouseFollowsFocus",v)
            }
            SectionTitle { text: I18n.t("Gaps") }
            SliderRow {
                label: I18n.t("Inner gaps"); desc: I18n.t("Per side") + " · " + 2 * page.inner + " px " + I18n.t("between windows")
                from: 0; to: 40; step: 1; unit: " px"; value: page.inner; dflt: 5
                onCommitted: v => page.save("gaps", {inner:v,outer:page.outer})
            }
            SliderRow {
                label: I18n.t("Outer gaps"); desc: I18n.t("Screen edge") + " · " + Math.max(2*page.inner,page.outer) + " px"
                from: 0; to: 80; step: 1; unit: " px"; value: page.outer; dflt: 5
                onCommitted: v => page.save("gaps", {inner:page.inner,outer:v})
            }
        }
    }
    Component {
        id: bordersC
        Column {
            spacing: 12
            SectionTitle { text: I18n.t("Borders") }
            SegRow {
                label: I18n.t("Border style")
                options: [{label:I18n.t("System"),value:"System"}, {label:I18n.t("Rounded"),value:"Rounded"}, {label:I18n.t("Square"),value:"Square"}]
                current: page.option("borderStyle","Rounded"); dflt: "Rounded"
                onChosen: v => page.save("borderStyle",v)
            }
            SliderRow {
                label: I18n.t("Border size"); desc: I18n.t("Thickness of window borders")
                from: 0; to: 12; step: 1; unit: " px"; value: page.config.border ?? page.live.border ?? 2; dflt: 2
                onCommitted: v => page.save("border",v)
            }
            SliderRow {
                label: I18n.t("Border offset"); desc: I18n.t("Distance from the window edge")
                from: -50; to: 50; step: 1; unit: " px"; value: page.option("borderOffset",0); dflt: 0
                onCommitted: v => page.save("borderOffset",v)
            }
            SliderRow {
                label: I18n.t("Inactive window opacity"); desc: I18n.t("Opacity of unfocused windows")
                from: 30; to: 100; step: 5; unit: "%"; value: page.config.opacity ?? page.live.opacity ?? 100; dflt: 100
                onCommitted: v => page.save("opacity",v)
            }
        }
    }
    Component {
        id: colorsC
        Column {
            spacing: 12
            SectionTitle { text: I18n.t("Border colors"); sub: I18n.t("Enter #RRGGBB and press Enter or Set.") }
            Repeater {
                model: [
                    {key:"border_single", label:I18n.t("Active border")},
                    {key:"border_unfocused", label:I18n.t("Inactive border")},
                    {key:"border_floating", label:I18n.t("Floating window")},
                    {key:"border_stack", label:I18n.t("Stacked windows")},
                    {key:"border_monocle", label:I18n.t("Monocle")},
                    {key:"border_unfocused_locked", label:I18n.t("Locked inactive window")}
                ]
                delegate: ColorRow {
                    visible: !!page.live[modelData.key]
                    label: modelData.label
                    reserved: 300
                    hex: page.option(modelData.key,"")
                    onCommitted: h => page.save(modelData.key,h)
                }
            }
        }
    }
    Component {
        id: stackC
        Column {
            spacing: 12
            SectionTitle { text: I18n.t("Stack tabs"); sub: I18n.t("Tabs switch between windows in the same tile.") }
            SegRow {
                label: I18n.t("Show tabs")
                options: [{label:I18n.t("Never"),value:"Never"}, {label:I18n.t("On stack"),value:"OnStack"}, {label:I18n.t("Always"),value:"Always"}]
                current: page.option("stackMode","OnStack"); dflt: "OnStack"
                onChosen: v => page.save("stackMode",v)
            }
            SegRow {
                label: I18n.t("Tab label")
                options: [{label:I18n.t("Window title"),value:"Title"}, {label:I18n.t("Process name"),value:"Process"}]
                current: page.option("stackLabel","Title"); dflt: "Title"
                onChosen: v => page.save("stackLabel",v)
            }
            SliderRow {
                label: I18n.t("Tab height"); unit: " px"
                from: 1; to: 100; step: 1; value: page.option("stackHeight",40); dflt: 40
                onCommitted: v => page.save("stackHeight",v)
            }
            SliderRow {
                label: I18n.t("Tab width"); unit: " px"
                from: 1; to: 500; step: 1; value: page.option("stackWidth",200); dflt: 200
                onCommitted: v => page.save("stackWidth",v)
            }
        }
    }
    Component {
        id: motionC
        Column {
            spacing: 12
            // The compositor does not include these fields in GlobalState.
            // The shipped Komorebi preset supplies the initial values.
            SectionTitle { text: I18n.t("Motion"); sub: I18n.t("Komorebi only. Values start from the installed preset.") }
            SliderRow {
                label: I18n.t("Window movement"); unit: " ms"
                from: 1; to: 1000; step: 1; value: page.option("movementMs",326); dflt: 326
                onCommitted: v => page.save("movementMs",v)
            }
            SliderRow {
                label: I18n.t("Workspace switch"); unit: " ms"
                from: 1; to: 1000; step: 1; value: page.option("workspaceMs",291); dflt: 291
                onCommitted: v => page.save("workspaceMs",v)
            }
            SegRow {
                label: I18n.t("Animation frame rate")
                options: ["30","60","120","240"].map(v => ({label:v, value:v}))
                current: String(page.option("animationFps",240)); dflt: "240"
                onChosen: v => page.save("animationFps",Number(v))
            }
        }
    }
}
