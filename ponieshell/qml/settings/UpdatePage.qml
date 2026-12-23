import QtQuick

// UpdatePage.qml @ f311fd2. The native service owns the job across Settings reloads.
Item {
    id: page
    readonly property var st: SettingsBackend.releaseInfo || ({ installed: SettingsBackend.shellVersion })
    readonly property bool checking: SettingsBackend.checkingRelease
    readonly property bool running: SettingsBackend.applyingRelease
    readonly property bool failed: SettingsBackend.releaseError !== ""
    readonly property bool finished: failed
    readonly property bool hasUpdate: !!st.update
    property int now: Math.floor(Date.now()/1000)
    property int started: 0
    readonly property var lv: ({ started: started })
    readonly property var steps: SettingsBackend.releaseLog.split("\n").filter(s => s.length).map(function(s,i,a) {
        return { k: i < a.length-1 ? "ok" : (page.failed ? "fail" : "run"), t: s }
    })
    readonly property var current: steps.length ? steps[steps.length-1] : null
    readonly property real progress: Math.min(0.95, Math.max(0, steps.length-1)/4)
    readonly property bool shown: visible && enabled && !!Window.window && Window.window.visible
    onShownChanged: if (shown) { now = Math.floor(Date.now()/1000); SettingsBackend.checkUpdates(1) }
    Component.onCompleted: if (shown) SettingsBackend.checkUpdates(1)
    Timer { running: page.shown && page.running; interval: 1000; repeat: true
        onTriggered: page.now = Math.floor(Date.now()/1000) }
    function check() { now = Math.floor(Date.now()/1000); SettingsBackend.checkUpdates(2) }
    function update() { started = now = Math.floor(Date.now()/1000); SettingsBackend.installRelease() }
    function fmtTime(s) {
        s = Math.max(0, s)
        const m = Math.floor(s / 60)
        return m > 0 ? I18n.t("%1 min %2 s", m, s % 60) : I18n.t("%1 s", s)
    }
    function ago(t) {
        if (!t) return ""
        const d = page.now - t
        if (d < 60) return I18n.t("just now")
        if (d < 3600) return I18n.t("%1 min ago", Math.floor(d / 60))
        if (d < 86400) return I18n.t("%1 h ago", Math.floor(d / 3600))
        return I18n.t("%1 days ago", Math.floor(d / 86400))
    }

    PageScroll {
        id: scroll
        anchors.fill: parent

        // ---------- the state, at the top ----------
        Rectangle {
            width: parent.width
            height: heroCol.implicitHeight + 44
            radius: M3.sq ? 0 : (M3.rXL)
            color: page.failed ? M3.alpha(M3.error, 0.16) : M3.primaryContainer
            clip: true
            Behavior on color { ColorAnimation { duration: 300 } }
            Rectangle { width: 240; height: 240; radius: M3.sq ? 0 : (120); x: parent.width - 260; y: -110; color: M3.alpha(M3.primary, 0.14) }
            Rectangle { width: 120; height: 120; radius: M3.sq ? 0 : (40); rotation: 22; x: parent.width - 150; y: parent.height - 70; color: M3.alpha(M3.primary, 0.10) }

            // the big round icon: turns while it updates
            Rectangle {
                id: badge
                x: 24; y: 22
                width: 76; height: 76; radius: M3.sq ? 0 : (38)
                color: M3.primary
                Icon {
                    id: upIcon
                    anchors.centerIn: parent
                    size: 34
                    // Minimal mode: a plain mark in the square (a round check in a square looked broken)
                    name: page.running ? "sync" : (page.failed ? (M3.sq ? "priority_high" : "error") : (page.finished && !page.hasUpdate ? (M3.sq ? "check" : "check_circle") : (page.hasUpdate ? "system_update_alt" : (M3.sq ? "done_all" : "verified"))))
                    glyph: page.running ? "" : (page.failed ? "" : (page.hasUpdate ? "" : ""))
                    color: M3.inkPrimary
                    // V6.01: when it stops it finishes its turn and stands upright again (it used to stay tilted)
                    RotationAnimation on rotation { running: page.running; from: 0; to: -360; duration: 1400; loops: Animation.Infinite
                        onRunningChanged: if (running) upSettle.stop(); else upSettle.go() }
                    NumberAnimation { id: upSettle; target: upIcon; property: "rotation"; to: 0; duration: 520; easing.type: Easing.OutCubic
                        function go() { const r = ((upIcon.rotation % 360) + 360) % 360; upIcon.rotation = r; from = r; restart() }
                        onFinished: upIcon.rotation = 0 }
                }
                // a ring that fills while it updates
                Canvas {
                    id: ring
                    anchors.fill: parent; anchors.margins: -7
                    visible: page.running || page.finished
                    property real p: page.progress
                    Behavior on p { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                    onPChanged: requestPaint()
                    Connections { target: M3; function onSqChanged() { ring.requestPaint() } }
                    onPaint: {
                        const c = getContext("2d"), r = width / 2 - 2
                        if (M3.sq) {
                            // Minimal mode: a square frame that fills clockwise from the top left
                            c.reset(); c.lineWidth = 3; c.lineCap = "butt"
                            const a = 2, s = width - 4, per = s * 4
                            c.strokeStyle = M3.alpha(M3.primary, 0.22); c.strokeRect(a, a, s, s)
                            let left = per * p
                            c.strokeStyle = M3.primary; c.beginPath(); c.moveTo(a, a)
                            const pts = [[a + s, a], [a + s, a + s], [a, a + s], [a, a]]
                            let x0 = a, y0 = a
                            for (let i = 0; i < 4 && left > 0; i++) {
                                const d = Math.min(s, left), t = d / s
                                c.lineTo(x0 + (pts[i][0] - x0) * t, y0 + (pts[i][1] - y0) * t)
                                left -= d; x0 = pts[i][0]; y0 = pts[i][1]
                            }
                            c.stroke()
                            return
                        }
                        c.reset(); c.lineWidth = 3.5; c.lineCap = "round"
                        c.strokeStyle = M3.alpha(M3.primary, 0.22); c.beginPath(); c.arc(width / 2, height / 2, r, 0, Math.PI * 2); c.stroke()
                        c.strokeStyle = M3.primary; c.beginPath(); c.arc(width / 2, height / 2, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * p); c.stroke()
                    }
                }
            }
            Column {
                id: heroCol
                x: 124; y: 22
                width: parent.width - 124 - 24
                spacing: 6
                T { kind: "title"; font.pixelSize: 26; font.weight: Font.Medium; color: M3.inkPrimaryC; width: parent.width; wrapMode: Text.WordWrap
                    text: page.running ? I18n.t("Updating...")
                        : page.failed ? I18n.t("The update did not finish")
                        : page.checking ? I18n.t("Looking for updates...")
                        : page.st.error ? I18n.t("Could not check for updates") : page.hasUpdate ? I18n.t("V%1 is available", page.st.latest)
                        : !page.st.checked ? I18n.t("Check for updates")
                        : I18n.t("You are up to date") }
                T { kind: "reading"; font.pixelSize: 13; color: M3.inkPrimaryC; opacity: 0.85; width: parent.width; wrapMode: Text.WordWrap
                    text: page.running ? (page.current ? page.current.t : I18n.t("Getting the newest version from GitHub..."))
                        : page.failed ? SettingsBackend.releaseError
                        : page.hasUpdate && page.st.setup === "r3-horizontal-v2" ? I18n.t("Upgrade this installation to Setup. Save your work and approve UAC to update PonieShell, Komorebi and AutoHotkey.")
                        : page.hasUpdate && page.st.setup ? I18n.t("Setup V%1 · Updates PonieShell, Komorebi and AutoHotkey. Save your work and approve UAC.", page.st.setup)
                        : page.hasUpdate ? I18n.t("You have V%1.", page.st.installed)
                        : I18n.t("PonieShell V%1", page.st.installed || "?") + (page.st.checked ? "  ·  " + I18n.t("checked %1", page.ago(page.st.checked)) : "") }
                // the progress line while it runs
                Item {
                    width: parent.width; height: page.running ? 22 : 0
                    visible: page.running
                    Rectangle {
                        y: 8; width: parent.width; height: 6; radius: M3.sq ? 0 : (3); color: M3.alpha(M3.primary, 0.2)
                        Rectangle { width: Math.max(12, parent.width * page.progress); height: parent.height; radius: M3.sq ? 0 : (3); color: M3.primary
                            Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } } }
                    }
                    T { anchors.right: parent.right; y: -10; font.pixelSize: 11; color: M3.inkPrimaryC; opacity: 0.7
                        text: page.lv.started ? page.fmtTime(page.now - page.lv.started) : "" }
                }
                Row {
                    spacing: 8
                    topPadding: 6
                    Btn { enabled: !page.checking; visible: !page.running && page.hasUpdate; primary: true; sym: "download"; icon: ""
                        text: page.failed ? I18n.t("Try again") : I18n.t("Update now"); onClicked: page.update() }
                    Btn { enabled: !page.checking; visible: !page.running; sym: "refresh"; icon: ""; primary: !page.hasUpdate && !page.failed
                        text: page.checking ? I18n.t("Checking...") : I18n.t("Check for updates"); onClicked: page.check() }
                    Btn { visible: page.running; sym: "hourglass_top"; icon: ""; variant: "text"; text: I18n.t("You can close Settings: it keeps going"); onClicked: {} }
                }
            }
        }
        T { visible: !!page.st.error && !page.running && !page.checking; text: page.st.error || ""; font.pixelSize: 12; color: M3.inkDim
            leftPadding: 6; width: parent.width; wrapMode: Text.WordWrap }

        // ---------- what the update is doing, live ----------
        SectionTitle {
            visible: page.running || page.steps.length > 0
            text: page.running ? I18n.t("Now") : I18n.t("Last update")
            sub: page.running ? I18n.t("Every step, as it happens.")
                : (page.lv.ended ? I18n.t("Finished %1, took %2.", page.ago(page.lv.ended), page.fmtTime(page.lv.ended - page.lv.started)) : "")
        }
        Rectangle {
            id: logBox
            visible: page.running || page.steps.length > 0
            width: parent.width
            height: Math.min(420, Math.max(80, stepList.contentHeight + 24))
            radius: M3.sq ? 0 : (M3.rL)
            color: M3.surfaceC
            border.width: 1; border.color: M3.outlineVariant
            clip: true
            ListView {
                id: stepList
                anchors.fill: parent; anchors.margins: 12
                model: page.steps
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height
                // the newest step stays in view while it runs
                onCountChanged: if (page.running) Qt.callLater(function() { stepList.positionViewAtEnd() })
                WheelScroll { flick: stepList }
                add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 220 } NumberAnimation { properties: "x"; from: 14; to: 0; duration: 260; easing.type: Easing.OutCubic } }
                delegate: Item {
                    width: stepList.width
                    height: modelData.k === "title" ? 34 : (modelData.k === "note" ? Math.max(18, nt.implicitHeight + 2) : Math.max(28, stx.implicitHeight + 8))
                    // a section of the installer
                    T { visible: modelData.k === "title"; anchors.bottom: parent.bottom; anchors.bottomMargin: 4; x: 4
                        textFormat: Text.PlainText; text: modelData.t; font.pixelSize: 12; font.weight: Font.DemiBold; color: M3.primary; font.letterSpacing: 0.4 }
                    // a step: a spinner while it runs, then ✔ or ✘
                    Item {
                        visible: modelData.k !== "title" && modelData.k !== "note"
                        anchors.fill: parent
                        Rectangle {
                            id: dot
                            x: 2; anchors.verticalCenter: parent.verticalCenter
                            width: 20; height: 20; radius: M3.sq ? 0 : (10)
                            color: modelData.k === "ok" ? M3.alpha(M3.primary, 0.18)
                                : modelData.k === "fail" ? M3.alpha(M3.error, 0.2)
                                : modelData.k === "warn" ? M3.alpha("#E8B04A", 0.2) : "transparent"
                            // the spinner: an arc that turns
                            Canvas {
                                anchors.fill: parent
                                visible: modelData.k === "run"
                                onPaint: { const c = getContext("2d"); c.reset(); c.lineWidth = 2.4; c.lineCap = "round"; c.strokeStyle = M3.primary
                                    c.beginPath(); c.arc(10, 10, 7.5, 0, Math.PI * 1.4); c.stroke() }
                                RotationAnimation on rotation { running: modelData.k === "run" && page.visible; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
                            }
                            T { visible: modelData.k !== "run"; anchors.centerIn: parent; font.pixelSize: 11; font.bold: true
                                text: modelData.k === "ok" ? "✓" : modelData.k === "fail" ? "✕" : modelData.k === "warn" ? "!" : "•"
                                color: modelData.k === "ok" ? M3.primary : modelData.k === "fail" ? M3.error : modelData.k === "warn" ? "#E8B04A" : M3.inkDim }
                        }
                        T {
                            id: stx
                            x: 32; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 36
                            textFormat: Text.PlainText; text: modelData.t
                            wrapMode: Text.WordWrap
                            font.pixelSize: 13
                            font.weight: modelData.k === "run" ? Font.Medium : Font.Normal
                            color: modelData.k === "run" ? M3.ink : (modelData.k === "fail" ? M3.error : (modelData.k === "info" ? M3.inkDim : M3.ink))
                            opacity: modelData.k === "ok" ? 0.82 : 1
                        }
                    }
                    T { id: nt; visible: modelData.k === "note"; x: 32; width: parent.width - 36; textFormat: Text.PlainText; text: modelData.t; wrapMode: Text.WordWrap
                        font.pixelSize: 11; color: M3.inkDim }
                }
            }
        }
        // ---------- what is new ----------
        SectionTitle {
            visible: (page.st.news || []).length > 0
            text: page.hasUpdate ? I18n.t("What is new in V%1", page.st.latest) : I18n.t("New in V%1", page.st.installed || "")
        }
        Column {
            visible: (page.st.news || []).length > 0
            width: parent.width
            spacing: 6
            Repeater {
                model: page.st.news || []
                delegate: Rectangle {
                    width: parent.width
                    height: nw.implicitHeight + 22
                    radius: M3.sq ? 0 : (M3.rM)
                    color: M3.surfaceC
                    Rectangle { x: 14; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: M3.sq ? 0 : (4); color: M3.primary }
                    T { id: nw; x: 34; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 48; wrapMode: Text.WordWrap
                        font.pixelSize: 13; textFormat: Text.PlainText; text: modelData.replace(/\*\*/g, "") }
                }
            }
            Btn { text: I18n.t("All changes on GitHub"); sym: "open_in_new"; icon: ""; variant: "text"
                onClicked: Qt.openUrlExternally("https://github.com/Ponie25/PonieWinShell/releases") }
        }
    }
}
