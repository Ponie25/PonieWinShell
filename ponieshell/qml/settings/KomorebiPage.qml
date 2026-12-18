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
    readonly property var tabs: [I18n.t("Layout"), I18n.t("Borders"), I18n.t("Border colors"), I18n.t("Stack tabs"), I18n.t("Motion")]
    readonly property var comps: [layoutC, bordersC, colorsC, stackC, motionC]
    Component.onCompleted: SettingsBackend.refreshLayout()
    Flow {
        id: tabsFlow
        x: 24
        y: 4
        width: parent.width - 48
        spacing: 6
        Repeater {
            model: page.tabs
            delegate: Rectangle {
                width: tabText.implicitWidth + 24
                height: 30
                radius: M3.sq ? 0 : (9)
                color: page.tab === index ? M3.primary : (tabMouse.containsMouse ? M3.surfaceHighest : M3.surfaceHigh)
                border.width: 1
                border.color: M3.surfaceHighest
                Behavior on color { ColorAnimation { duration: 140 } }
                T {
                    id: tabText
                    anchors.centerIn: parent
                    text: modelData
                    font.pixelSize: 12
                    color: page.tab === index ? M3.inkPrimary : "#F6F5F4"
                }
                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.tab = index
                }
            }
        }
    }
    PageScroll {
        id: scroll
        anchors.fill: parent
        anchors.topMargin: tabsFlow.y + tabsFlow.height + 14
        SectionTitle {
            text: "Komorebi"
            sub: SettingsBackend.toolError ? I18n.t(SettingsBackend.toolError)
                : page.live.offline ? I18n.t("Komorebi did not respond")
                : page.live.inner === undefined ? I18n.t("Loading…")
                : I18n.t("Changes are saved automatically. Column count is local to the current workspace.")
        }
        Btn { text: I18n.t("Refresh"); sym: "refresh"; onClicked: SettingsBackend.refreshLayout() }
        Loader {
            id: contentLoader
            width: parent.width
            active: page.live.inner !== undefined && !page.live.offline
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
        id: layoutC
        Column {
            spacing: 12
            SectionTitle { text: I18n.t("Layout") }
            SliderRow {
                visible: !!page.live.target
                label: I18n.t("Visible columns")
                desc: I18n.t("Scrolling · workspace %1 only", (page.live.target?.workspace ?? 0) + 1)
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
