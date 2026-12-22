#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook True

CoordMode "Mouse", "Screen"
; AHK counts raw wheel events before WheelWorkspace can throttle them.
; Allow bursts from high-resolution wheels, retaining the runaway guard.
A_HotkeyInterval := 150
A_MaxHotkeysPerInterval := 1200
pendingColumnSync := 0
focusGeneration := 0

if !ProcessExist("komorebi.exe") {
    EnvSet "PATH", A_ScriptDir "\bin;" EnvGet("PATH")
    ; Prefer the patched build of the same nightly. Keep the stock binary in
    ; place for komorebic and retry it only if the patched process exits.
    for wmBinary in [A_ScriptDir "\bin\ponie\komorebi.exe", A_ScriptDir "\bin\komorebi.exe"] {
        if ProcessExist("komorebi.exe")
            break
        if !FileExist(wmBinary)
            continue
        try Run('"' wmBinary '" --config="' A_ScriptDir '\komorebi.json"', A_ScriptDir, "Hide")
        wmStartTick := A_TickCount
        while ProcessExist("komorebi.exe") && A_TickCount - wmStartTick < 3000 {
            wmStartReply := ReadKomorebi('{"type":"State"}')
            if wmStartReply && wmStartReply.Text != "" {
                wmStartReply := 0
                break
            }
            Sleep 50
        }
        ; A hidden launch at logon can exit before the IPC socket is ready.
        ; komorebic start resolves komorebi.exe by name. Retry this build
        ; through the existing launcher before falling back to stock.
        if !ProcessExist("komorebi.exe") && wmBinary = A_ScriptDir "\bin\ponie\komorebi.exe" {
            wmPath := EnvGet("PATH")
            EnvSet "PATH", A_ScriptDir "\bin\ponie;" wmPath
            try Komorebi('start --config "' A_ScriptDir '\komorebi.json"')
            finally EnvSet "PATH", wmPath
        }
    }
    if !ProcessExist("komorebi.exe")
        Komorebi('start --config "' A_ScriptDir '\komorebi.json"')
    ; Duration comes from komorebi.json and the active shell profile.
    ; Do not overwrite a profile which connected during startup.
}

A_IconTip := "Komorebi · Ponie"
SetTimer CheckPonieProtocol, -1500
A_TrayMenu.Add("Stop Komorebi for this session", StopKomorebi)
panBridge := 0
draggingWindow := false
resizeAnimationsPaused := false
columnFocusQueue := []
columnFocusSocket := -1
columnFocusDeadline := 0
OnExit ClosePanBridge
OnExit ResumeResizeAnimations
try PanInput()

; Keep Explorer running. Never persist hidden taskbars or disable shell policy.
desktopMessage := DllCall("RegisterWindowMessage", "Str", "PonieShell.Desktop.v1", "UInt")
desktopBar := 0
desktopHistory := false
desktopPaused := false
standaloneWinLauncher := false  ; Set true to reopen Launcher on a bare Win release.
; Xbox sees Win+G outside the keyboard hook. Keep Win local until we
; know the chord. Ignore our own level-0 events and pass modifiers through.
pendingWin := ""
winForwarded := false
winGameDown := false
winInput := InputHook("I1 L0")
winInput.KeyOpt("{All}", "NS")
winInput.KeyOpt("{LWin}{RWin}{LShift}{RShift}{LCtrl}{RCtrl}{LAlt}{RAlt}", "-NSV")
winInput.OnKeyDown := WinPrefixKey
winInput.OnKeyUp := WinPrefixRelease
hiddenTaskbars := Map()
OnExit RestoreExplorer
SetTimer CheckDesktop, 500
CheckDesktop()

DesktopRequest(hwnd, command := 0) {
    global desktopMessage, desktopBar
    static serial := 0
    result := 0
    ; Fullscreen hides the Bar but keeps its HWND and command handler alive.
    ; Only a reply from the Qt event loop confirms that the shell is ready.
    if !desktopMessage || !hwnd || !DllCall("IsWindow", "Ptr", hwnd)
        return 0
    if command {
        origin := DllCall("GetForegroundWindow", "Ptr")
        request := ++serial
        pid := 0
        DllCall("GetWindowThreadProcessId", "Ptr", hwnd, "UInt*", &pid)
        if !pid
            return 0
        before := Map()
        for id in WinGetList("ahk_pid " pid)
            before[id] := true
        DllCall("AllowSetForegroundWindow", "UInt", pid)
    }
    if !DllCall("SendMessageTimeout", "Ptr", hwnd, "UInt", desktopMessage, "UPtr", command,
        "Ptr", 0, "UInt", 0x23, "UInt", 100, "UPtr*", &result, "Ptr")
        return 0
    if !command || !result || command >= 6
        return result
    ; Windows can refuse Qt's requestActivate after the global hook. Only
    ; activate a newly shown input panel of this shell, never the bar or a toast.
    Loop 20 {
        Sleep 16
        if request != serial || desktopBar != hwnd
            break
        active := DllCall("GetForegroundWindow", "Ptr")
        for id in WinGetList("ahk_pid " pid) {
            try {
                expected := command = 4 ? "PonieShell Game Bar" : command = 5 ? "PonieShell Desktop Menu" : "PonieShell"
                if before.Has(id) || WinGetTitle(id) != expected || WinGetExStyle(id) & 0x08000000
                    continue
                if active != id {
                    if active != origin && active != hwnd
                        return result
                    WinActivate id
                }
                if origin && origin != hwnd && !before.Has(origin) && WinActive(id) {
                    restore := RestorePanelFocus.Bind(id, origin, WinGetPID(origin))
                    SetTimer restore, -80
                }
                return result
            }
        }
        if active != origin && active != hwnd
            break
    }
    return result
}

RestorePanelFocus(panel, origin, pid) {
    global desktopBar
    if !desktopBar
        return
    active := DllCall("GetForegroundWindow", "Ptr")
    if active = panel && DllCall("IsWindowVisible", "Ptr", panel) {
        SetTimer RestorePanelFocus.Bind(panel, origin, pid), -80
        return
    }
    ; A click or app launch can legitimately move focus elsewhere.
    try {
        if active = desktopBar && WinGetPID(origin) = pid && WinGetMinMax(origin) != -1
            && DllCall("IsWindowVisible", "Ptr", origin) && WinActive(desktopBar)
            WinActivate origin
    }
}

IsExplorerBar(hwnd) {
    try return WinGetClass(hwnd) ~= "^Shell_(Secondary)?TrayWnd$" && WinGetProcessName(hwnd) = "explorer.exe"
    catch
        return false
}

RestoreExplorer(*) {
    global desktopBar, desktopHistory, hiddenTaskbars, pendingWin
    if pendingWin
        WinPrefixUp(pendingWin, false)
    desktopBar := 0
    desktopHistory := false
    DetectHiddenWindows true
    for hwnd, pid in hiddenTaskbars {
        try {
            if IsExplorerBar(hwnd) && WinGetPID(hwnd) = pid && !DllCall("IsWindowVisible", "Ptr", hwnd)
                DllCall("ShowWindowAsync", "Ptr", hwnd, "Int", 4) ; SW_SHOWNOACTIVATE
        }
    }
    hiddenTaskbars.Clear()
}

CheckDesktop() {
    global desktopPaused, desktopBar, desktopHistory, hiddenTaskbars, pendingWin
    static misses := 0
    ; A missed Win-up must not leave the suppressing InputHook armed indefinitely.
    if pendingWin && !GetKeyState(pendingWin, "P")
        WinPrefixUp(pendingWin, false)
    if desktopPaused
        return
    hwnd := desktopBar
    ready := DesktopRequest(hwnd)
    if !ready && hwnd && DllCall("IsWindow", "Ptr", hwnd) && ++misses < 3
        return
    if !ready {
        if hwnd
            RestoreExplorer()
        ; Also find the Bar when the script starts during fullscreen. Keep
        ; normal visibility filtering for panel activation and Explorer.
        previous := A_DetectHiddenWindows
        DetectHiddenWindows true
        try candidates := WinGetList("ahk_exe PonieShell.exe")
        finally DetectHiddenWindows previous
        for candidate in candidates {
            ready := DesktopRequest(candidate)
            if ready {
                hwnd := candidate
                break
            }
        }
    }
    if !ready || desktopPaused
        return
    misses := 0
    desktopBar := hwnd
    desktopHistory := !!(ready & 2)
    ; Explorer can recreate either HWND after login or a display change.
    for name in ["Shell_TrayWnd", "Shell_SecondaryTrayWnd"] {
        for id in WinGetList("ahk_class " name) {
            try {
                if IsExplorerBar(id) && DllCall("IsWindowVisible", "Ptr", id) {
                    hiddenTaskbars[id] := WinGetPID(id)
                    DllCall("ShowWindowAsync", "Ptr", id, "Int", 0)
                }
            }
        }
    }
}

DesktopWinUp(key) {
    global desktopBar, standaloneWinLauncher
    ; Only the actual release has a reliable prior key for both physical
    ; and injected chords. A physical KeyWait can return while Win is down.
    if standaloneWinLauncher && A_PriorKey = key && desktopBar
        DesktopRequest(desktopBar, 1)
}

ToggleDesktop() {
    global desktopPaused
    desktopPaused := !desktopPaused
    if desktopPaused
        RestoreExplorer()
    else
        CheckDesktop()
}

CheckPonieProtocol() {
    try {
        reply := ReadKomorebi('{"type":"State"}')
        if !reply || reply.Text = ""
            return
        offset := 1
        state := ReadStateValue(reply.Text, &offset)
        if state.Get("ponie_protocol", 0) != 1 {
            path := "Unknown executable"
            try path := ProcessGetPath("komorebi.exe")
            A_IconTip := "Komorebi · Compatibility mode"
            TrayTip "Workspace pins and checked commands are unavailable." Chr(10) path, "Komorebi · Compatibility mode", 2
        }
    }
}

ExtendedWorkspaceKeys() {
    ; Read only on optional chords. Ordinary app shortcuts remain untouched
    ; unless the user opted in. Never execute profile text.
    static checked := -500, enabled := false
    if A_TickCount >= checked && A_TickCount - checked < 400
        return enabled
    checked := A_TickCount
    enabled := false
    try {
        root := EnvGet("PONIESHELL_RICE_DIR")
        if root = ""
            root := EnvGet("USERPROFILE") "\.config\rice"
        offset := 1
        prefs := ReadStateValue(FileRead(root "\settings-app.json", "UTF-8"), &offset)
        enabled := prefs.Get("extendedWorkspaceKeys", false) = true
    }
    return enabled
}

LastReachableWorkspace(workspaces) {
    ; Match the Rust backend. Visiting the spare alone never allocates another.
    spaces := workspaces["elements"]
    Loop spaces.Length {
        index := spaces.Length - A_Index + 1
        ws := spaces[index]
        floats := ws["floating_windows"]
        if ws["containers"]["elements"].Length || ws["monocle_container"] || ws["maximized_window"]
            || ws.Get("pinned", false) || (ws.Has("name") && RegExMatch(ws["name"], "[^0-9]"))
            || (floats is Array ? floats.Length : floats["elements"].Length)
            return Min(index, spaces.Length - 1) ; zero-based index of the spare
    }
    return 0
}

MoveWindowToWorkspace(target, *) {
    global draggingWindow
    if draggingWindow
        return
    ; rice-niri Mod+Shift+number moves one window, even inside a stack.
    ; Use the same HWND/PID-checked IPC as Overview, never a container fallback.
    hwnd := DllCall("GetForegroundWindow", "Ptr")
    try {
        if !hwnd
            return
        pid := WinGetPID(hwnd)
        reply := ReadKomorebi('{"type":"State"}')
        if !reply || !reply.Text
            return
        offset := 1
        monitors := ReadStateValue(reply.Text, &offset)["monitors"]
        spaces := monitors["elements"][monitors["focused"] + 1]["workspaces"]
        source := spaces["focused"]
        last := LastReachableWorkspace(spaces)
        ; Never silently redirect a single window to an unrelated desktop.
        if target > last {
            ToolTip "Workspace " (target + 1) " unavailable. Last workspace: " (last + 1)
            SetTimer DismissWorkspaceNotice, -1600
            return
        }
        if target = source || DllCall("GetForegroundWindow", "Ptr") != hwnd
            return
        ; Follow in the same WM command so the old workspace never reflows on screen.
        ReadKomorebi('{"type":"MoveWorkspaceFollow","content":[' source ',' target ',' hwnd ',' pid ']}', 1200)
    } catch {
        ; The window or the WM may have disappeared during the request.
        return
    }
}

DismissWorkspaceNotice() {
    ToolTip()
}

Komorebi(command, *) {
    if RegExMatch(command, "^cycle-(move-to-|move-)?workspace (next|previous)$") {
        try {
            reply := ReadKomorebi('{"type":"State"}')
            offset := 1
            monitors := ReadStateValue(reply.Text, &offset)["monitors"]
            monitor := monitors["elements"][monitors["focused"] + 1]
            spaces := monitor["workspaces"]
            if (InStr(command, "previous") ? spaces["focused"] = 0 : spaces["focused"] >= LastReachableWorkspace(spaces))
                return 0
        } catch {
            ; Keep the original dispatch if Komorebi is reconnecting.
        }
    }
    ; Same SocketMessage values as komorebic. Wait for EOF to preserve ordering.
    static direct := Map(
        "focus up", '{"type":"FocusWindow","content":"Up"}',
        "focus down", '{"type":"FocusWindow","content":"Down"}',
        "move up", '{"type":"MoveWindow","content":"Up"}',
        "move down", '{"type":"MoveWindow","content":"Down"}',
        "move left", '{"type":"MoveWindow","content":"Left"}',
        "move right", '{"type":"MoveWindow","content":"Right"}',
        "consume left", '{"type":"Consume","content":"Left"}',
        "consume right", '{"type":"Consume","content":"Right"}',
        "cycle-workspace next", '{"type":"CycleFocusWorkspace","content":"Next"}',
        "cycle-workspace previous", '{"type":"CycleFocusWorkspace","content":"Previous"}',
        "cycle-move-to-workspace next", '{"type":"CycleMoveContainerToWorkspace","content":"Next"}',
        "cycle-move-to-workspace previous", '{"type":"CycleMoveContainerToWorkspace","content":"Previous"}',
        "focus-workspace 0", '{"type":"FocusWorkspaceNumber","content":0}',
        "focus-workspace 1", '{"type":"FocusWorkspaceNumber","content":1}',
        "focus-workspace 2", '{"type":"FocusWorkspaceNumber","content":2}',
        "focus-workspace 3", '{"type":"FocusWorkspaceNumber","content":3}',
        "toggle-monocle", '{"type":"ToggleMonocle"}',
        "expel", '{"type":"Expel"}',
        "scrolling-layout-full-width", '{"type":"ScrollingLayoutFullWidth"}',
        "center-focus", '{"type":"CenterFocus"}',
        "toggle-column-stack", '{"type":"ToggleColumnStack"}',
        "toggle-workspace-layer", '{"type":"ToggleWorkspaceLayer"}',
        "resize-axis horizontal increase", '{"type":"ResizeWindowAxis","content":["Horizontal","Increase"]}',
        "resize-axis horizontal decrease", '{"type":"ResizeWindowAxis","content":["Horizontal","Decrease"]}',
        "resize-axis vertical increase", '{"type":"ResizeWindowAxis","content":["Vertical","Increase"]}',
        "resize-axis vertical decrease", '{"type":"ResizeWindowAxis","content":["Vertical","Decrease"]}'
    )
    if direct.Has(command) {
        sent := false
        reply := ReadKomorebi(direct[command], 180, &sent)
        ; A timeout after writing is ambiguous. Never repeat a move or toggle.
        if sent
            return reply ? 0 : 1
    }
    return RunWait('"' A_ScriptDir '\bin\komorebic.exe" ' command, A_ScriptDir, "Hide")
}

OpenKomorebiSocket() {
    static ready := DllCall("Ws2_32\WSAStartup", "UShort", 0x202, "Ptr", Buffer(512), "Int") = 0
    path := EnvGet("LOCALAPPDATA") "\komorebi\komorebi.sock"
    if !ready || StrPut(path, "UTF-8") > 108
        return -1

    address := Buffer(110, 0)
    NumPut("UShort", 1, address) ; AF_UNIX
    StrPut(path, address.Ptr + 2, 108, "UTF-8")
    socket := DllCall("Ws2_32\socket", "Int", 1, "Int", 1, "Int", 0, "Ptr")
    if socket = -1
        return -1
    if DllCall("Ws2_32\connect", "Ptr", socket, "Ptr", address, "Int", address.Size, "Int") != 0 {
        DllCall("Ws2_32\closesocket", "Ptr", socket, "Int")
        return -1
    }
    return socket
}

WriteKomorebi(socket, message) {
    message .= "`n"
    packet := Buffer(StrPut(message, "UTF-8"))
    StrPut(message, packet, "UTF-8")
    sent := 0
    while sent < packet.Size - 1 {
        bytes := DllCall("Ws2_32\send", "Ptr", socket, "Ptr", packet.Ptr + sent,
            "Int", packet.Size - 1 - sent, "Int", 0, "Int")
        if bytes <= 0
            return false
        sent += bytes
    }
    return true
}

SendKomorebi(message) {
    socket := OpenKomorebiSocket()
    if socket = -1
        return false
    try return WriteKomorebi(socket, message)
    finally DllCall("Ws2_32\closesocket", "Ptr", socket, "Int")
}

ReadKomorebi(message, timeout := 180, &sent := false) {
    sent := false
    socket := OpenKomorebiSocket()
    if socket = -1
        return 0
    try {
        if !WriteKomorebi(socket, message)
            return 0
        sent := true
        DllCall("Ws2_32\shutdown", "Ptr", socket, "Int", 1, "Int")
        DllCall("Ws2_32\setsockopt", "Ptr", socket, "Int", 0xFFFF, "Int", 0x1006,
            "Int*", &timeout, "Int", 4, "Int") ; SO_RCVTIMEO
        data := Buffer(65536, 0)
        used := 0
        Loop {
            if used = data.Size {
                if data.Size >= 1048576
                    return 0
                data.Size *= 2
            }
            count := DllCall("Ws2_32\recv", "Ptr", socket, "Ptr", data.Ptr + used,
                "Int", data.Size - used, "Int", 0, "Int")
            if count < 0
                return 0
            if !count
                return {Text: used ? StrGet(data, used, "UTF-8") : ""}
            used += count
        }
    } finally {
        DllCall("Ws2_32\closesocket", "Ptr", socket, "Int")
    }
}

MovementDelay() {
    ; State exposes this field before the monitor tree. Read once per burst,
    ; not on every wheel event. A zero duration still needs one event loop turn.
    try {
        reply := ReadKomorebi('{"type":"State"}', 90)
        if reply && RegExMatch(reply.Text, '"movement_ms"\s*:\s*(\d+)', &match)
            return Max(1, Min(60000, Integer(match[1])))
    }
    return 326 ; legacy WM or IPC timeout
}

CancelColumnSync() {
    global pendingColumnSync, focusGeneration
    focusGeneration += 1
    if pendingColumnSync
        SetTimer pendingColumnSync, 0
    pendingColumnSync := 0
}

ScheduleColumnSync(origin, delay, generation) {
    global pendingColumnSync, focusGeneration
    if generation != focusGeneration
        return
    pendingColumnSync := SyncColumnFocus.Bind(origin, true, 0, delay, generation)
    SetTimer pendingColumnSync, -delay
}

FocusColumn(direction) {
    global columnFocusQueue, columnFocusSocket
    Critical "On"
    CancelColumnSync()
    columnFocusQueue.Push(direction)
    if columnFocusSocket = -1
        DispatchColumnFocus()
}

DispatchColumnFocus() {
    global columnFocusQueue, columnFocusSocket, columnFocusDeadline, draggingWindow
    static origin := 0
    Critical "On"
    if columnFocusSocket != -1 {
        reply := Buffer(1)
        received := DllCall("Ws2_32\recv", "Ptr", columnFocusSocket, "Ptr", reply, "Int", 1, "Int", 0, "Int")
        if received > 0 || (received = -1 && DllCall("Ws2_32\WSAGetLastError", "Int") = 10035
            && DllCall("GetTickCount64", "UInt64") < columnFocusDeadline)
            return
        DllCall("Ws2_32\closesocket", "Ptr", columnFocusSocket, "Int")
        columnFocusSocket := -1
    }
    if !columnFocusQueue.Length {
        SetTimer DispatchColumnFocus, 0
        ; Windows can reject a foreground change even after IPC completed.
        ; Recheck once at the end of the burst, when the transition has settled.
        generation := focusGeneration
        Critical "Off"
        delay := MovementDelay()
        if generation != focusGeneration
            return
        ScheduleColumnSync(0, delay, generation)
        SyncColumnFocus(0, false, origin, delay, generation)
        return
    }
    if draggingWindow {
        SetTimer DispatchColumnFocus, 8
        return
    }
    direction := columnFocusQueue.RemoveAt(1)
    origin := DllCall("GetForegroundWindow", "Ptr")
    socket := OpenKomorebiSocket()
    commandSent := socket != -1 && WriteKomorebi(socket, '{"type":"FocusWindow","content":"' direction '"}')
    if commandSent {
        ; EOF acknowledges the command even if focus is already at the edge of the strip.
        DllCall("Ws2_32\shutdown", "Ptr", socket, "Int", 1, "Int") ; SD_SEND
        nonBlocking := 1
        if DllCall("Ws2_32\ioctlsocket", "Ptr", socket, "UInt", 0x8004667E, "UInt*", &nonBlocking, "Int") = 0 {
            columnFocusSocket := socket
            columnFocusDeadline := DllCall("GetTickCount64", "UInt64") + 1500
        }
    }
    if socket != -1 && columnFocusSocket = -1
        DllCall("Ws2_32\closesocket", "Ptr", socket, "Int")
    if !commandSent
        Komorebi("focus " StrLower(direction))
    SetTimer DispatchColumnFocus, 8
}

SyncColumnFocus(panOrigin, settled, origin, delay, generation) {
    global columnFocusQueue, columnFocusSocket, draggingWindow
    static atAck := 0
    if generation != focusGeneration
        return
    if !settled
        atAck := 0
    ; FocusStackWindow targets the pointer's monitor. Never redirect across screens.
    if MonitorGetCount() != 1 || draggingWindow || GetKeyState("MButton", "P")
        return
    active := DllCall("GetForegroundWindow", "Ptr")
    if !active || (panOrigin && panOrigin != active)
        return
    try {
        ; A visible but unchanged foreground can mean Windows refused focus.
        ; Skip the round trip when activation has already succeeded.
        if !settled {
            atAck := active
            WinGetPos &left, , &width, , active
            if active != origin && left + width / 2 >= 0 && left + width / 2 < A_ScreenWidth
                return
        } else if !panOrigin && (active != atAck || columnFocusQueue.Length || columnFocusSocket != -1) {
            return
        }
        result := ReadKomorebi('{"type":"State"}')
        if !result || !result.Text || generation != focusGeneration
            return
        offset := 1
        monitors := ReadStateValue(result.Text, &offset)["monitors"]
        monitor := monitors["elements"][monitors["focused"] + 1]
        workspaces := monitor["workspaces"]
        ws := workspaces["elements"][workspaces["focused"] + 1]
        if ws["layer"] != "Tiling" || ws["monocle_container"] || ws["maximized_window"]
            || ws["layout"]["Default"] != "Scrolling"
            return
        containers := ws["containers"]
        idx := containers["focused"] + 1
        windows := containers["elements"][idx]["windows"]
        target := windows["elements"][windows["focused"] + 1]["hwnd"]
        if panOrigin || (active != target && (settled || active = origin)) {
            ; A pan can move Komorebi focus while Windows still points at the parked tile.
            if active = target
                return
            idx := 0
            for i, container in containers["elements"] {
                group := container["windows"]
                if group["elements"][group["focused"] + 1]["hwnd"] = active {
                    idx := i
                    break
                }
            }
            if !idx
                return
            if !panOrigin {
                ; Repair only a failed switch between two live tiles on this
                ; workspace. Leave clicks, typing, popups and newer commands alone.
                hidden := 0
                if !columnFocusQueue.Length && columnFocusSocket = -1 && !draggingWindow
                    && active = atAck && WinActive(active)
                    && (settled ? A_TimeIdlePhysical >= delay // 2 : active = origin)
                    && !GetKeyState("LButton", "P") && !GetKeyState("RButton", "P")
                    && DllCall("IsWindowVisible", "Ptr", target) && !DllCall("IsIconic", "Ptr", target)
                    && !DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", target, "UInt", 14, "Int*", &hidden, "UInt", 4)
                    && !hidden
                    WinActivate target
                return
            }
        } else if active != target
            return
        ; FocusWindow selects a container before FocusChange lays out Scrolling.
        ; If the active window is parked, re-focus the same member via Komorebi.
        tile := ws["latest_layout"][idx]
        area := monitor["work_area_size"]
        center := tile["left"] + tile["right"] / 2
        if center >= area["left"] && center < area["left"] + area["right"]
            return
        if !columnFocusQueue.Length && columnFocusSocket = -1 && !draggingWindow
            && !GetKeyState("MButton", "P") && DllCall("GetForegroundWindow", "Ptr") = active && DllCall("IsWindow", "Ptr", target)
            SendKomorebi('{"type":"FocusStackWindow","content":' windows["focused"] '}')
    }
}

ToggleFloating() {
    global draggingWindow
    if draggingWindow
        return
    ; Make the float-to-tile transition land before a resize can take hold of its old rectangle.
    commands := '{"type":"Animation","content":[false,null]}`n'
        . '{"type":"ToggleFloat"}`n'
        . '{"type":"Animation","content":[true,null]}'
    if !SendKomorebi(commands) {
        Komorebi("animation disable")
        try Komorebi("toggle-float")
        finally Komorebi("animation enable")
    }
}

StopKomorebi(*) {
    if Komorebi("stop") = 0
        ExitApp()
}

WheelWorkspace(direction, moveWindow := false, wheel := true) {
    static lastTick := -150, lastPreview := -50
    tick := DllCall("GetTickCount64", "UInt64")
    ; Keep the desktop still until Overview.qml commits its selection.
    ; Target the visible Qt window even if the bar has just taken focus.
    overview := moveWindow ? 0 : WinExist("PonieShell Overview ahk_exe pythonw.exe")
    if !moveWindow && !overview
        overview := WinExist("PonieShell Overview ahk_exe PonieShell.exe")
    if !moveWindow && !overview
        overview := WinExist("PonieShell Overview ahk_exe python.exe")
    if overview {
        if wheel {
            if tick - lastPreview < 50
                return
            lastPreview := tick
        }
        key := direction = "next" ? 0x28 : 0x26
        scan := direction = "next" ? 0x01500001 : 0x01480001
        ; WM_KEYDOWN / WM_KEYUP. Never fall through if it closes during dispatch.
        try {
            PostMessage 0x100, key, scan,, "ahk_id " overview
            PostMessage 0x101, key, scan | 0xC0000000,, "ahk_id " overview
        }
        return
    }
    if wheel {
        if tick - lastTick < 150
            return
        lastTick := tick
    }
    Komorebi((moveWindow ? "cycle-move-to-workspace " : "cycle-workspace ") direction)
}

PanInput() {
    global panBridge
    if !panBridge || panBridge.Status {
        shell := ComObject("WScript.Shell")
        panBridge := shell.Exec('"' A_ScriptDir '\bin\komorebic-no-console.exe" pan --stream')
    }
    return panBridge.StdIn
}

ClosePanBridge(*) {
    global panBridge
    if panBridge
        try panBridge.StdIn.Close()
    panBridge := 0
}

DragView() {
    CancelColumnSync()
    generation := focusGeneration
    MouseGetPos &startX, &startY
    axis := ""
    stream := 0
    lastX := startX
    y := startY
    monitorWidth := A_ScreenWidth
    Loop MonitorGetCount() {
        MonitorGet A_Index, &left, &top, &right, &bottom
        if startX >= left && startX < right && startY >= top && startY < bottom {
            monitorWidth := right - left
            break
        }
    }

    try {
        while GetKeyState("MButton", "P") && !GetKeyState("Escape", "P") {
            MouseGetPos &x, &y
            if axis = "" && (x - startX)**2 + (y - startY)**2 >= 64 {
                axis := Abs(x - startX) > Abs(y - startY) ? "horizontal" : "vertical"
                if axis = "horizontal" {
                    origin := DllCall("GetForegroundWindow", "Ptr")
                    frequency := 0
                    DllCall("QueryPerformanceFrequency", "Int64*", &frequency)
                    stamp := 0
                    delay := MovementDelay()
                    stream := PanInput()
                    stream.WriteLine("begin")
                }
            }
            if stream && x != lastX {
                ; Komorebi maps 10 cm of gesture travel to one screen width.
                travel := (x - lastX) * 10.0 / monitorWidth
                DllCall("QueryPerformanceCounter", "Int64*", &stamp)
                stream.WriteLine("move dx=" Format("{:.6f}", travel) " t=" Format("{:.3f}", stamp * 1000 / frequency))
                lastX := x
            }
            ; Match the compositor's presentation cadence only during a horizontal drag.
            if !stream || DllCall("dwmapi\DwmFlush", "Int") != 0
                Sleep 8
        }
        if stream {
            if GetKeyState("Escape", "P")
                stream.WriteLine("cancel")
            else {
                ; Sample release too: SwipeTracker measures the last 150 ms of input.
                MouseGetPos &x
                travel := (x - lastX) * 10.0 / monitorWidth
                DllCall("QueryPerformanceCounter", "Int64*", &stamp)
                stream.WriteLine("move dx=" Format("{:.6f}", travel) " t=" Format("{:.3f}", stamp * 1000 / frequency))
                stream.WriteLine("end")
                if origin
                    ScheduleColumnSync(origin, delay, generation)
            }
        } else if axis = "vertical" && Abs(y - startY) >= 100 && !GetKeyState("Escape", "P")
            Komorebi("cycle-workspace " (y < startY ? "next" : "previous"))
    } catch OSError {
        ClosePanBridge()
    }
}

; Match native/src/active.rs::full. A normal maximized window still has
; non-client borders. Leave a fullscreen game or F11 surface in place.
FullscreenClient(hwnd) {
    try {
        WinGetClientPos &x, &y, &w, &h, hwnd
        Loop MonitorGetCount() {
            MonitorGet A_Index, &left, &top, &right, &bottom
            if x <= left && y <= top && x + w >= right && y + h >= bottom
                return true
        }
        return false
    } catch TargetError {
        return true
    }
}

DragWindow() {
    global draggingWindow
    if draggingWindow
        return
    MouseGetPos &startX, &startY, &hwnd
    if !hwnd || WinGetClass(hwnd) ~= "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$" || WinGetMinMax(hwnd) || FullscreenClient(hwnd)
        return
    draggingWindow := true
    started := false
    hint := 0
    try {
        SetWinDelay 0
        WinActivate hwnd
        WinGetPos &left, &top, , , hwnd
        lastDx := lastDy := 0

        while GetKeyState("LButton", "P") && WinExist(hwnd) {
            MouseGetPos &x, &y
            dx := x - startX
            dy := y - startY
            if dx = lastDx && dy = lastDy {
                if DllCall("dwmapi\DwmFlush", "Int") != 0
                    Sleep 8
                continue
            }
            lastDx := dx
            lastDy := dy
            if !started {
                if dx**2 + dy**2 < 64 {
                    if DllCall("dwmapi\DwmFlush", "Int") != 0
                        Sleep 8
                    continue
                }
                ; niri InsertHint default fill. Only Komorebi can show it, for a tiled move.
                hint := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x08080020", "PonieShell InsertHint " hwnd)
                hint.BackColor := "7FC8FF"
                DllCall("SetLayeredWindowAttributes", "Ptr", hint.Hwnd, "UInt", 0, "UChar", 128, "UInt", 2)
                DllCall("NotifyWinEvent", "UInt", 0x000A, "Ptr", hwnd, "Int", 0, "Int", 0)
                started := true
                Sleep 25
            }
            WinMove left + dx, top + dy, , , hwnd
            if DllCall("dwmapi\DwmFlush", "Int") != 0
                Sleep 8
        }
    } catch TargetError {
        ; The window can close while a button is held.
    } finally {
        if started && WinExist(hwnd)
            DllCall("NotifyWinEvent", "UInt", 0x000B, "Ptr", hwnd, "Int", 0, "Int", 0)
        if hint
            hint.Destroy()
        draggingWindow := false
    }
}

ResizeTarget(hwnd, x, y) {
    if !hwnd
        return 0
    class := WinGetClass(hwnd)
    if class ~= "^(Shell_TrayWnd|Shell_SecondaryTrayWnd)$"
        return 0
    if WinGetProcessName(hwnd) != "komorebi.exe" && !(class ~= "^(Progman|WorkerW)$")
        return hwnd

    ; Resolve an overlay or a click just outside the frame to the nearest eligible window.
    nearest := 0
    nearestDistance := 13
    for candidate in WinGetList() {
        try {
            if WinGetProcessName(candidate) = "komorebi.exe" || WinGetClass(candidate) ~= "^(Progman|WorkerW|Shell_TrayWnd|Shell_SecondaryTrayWnd)$"
                continue
            if WinGetMinMax(candidate) = -1
                continue
            cloaked := 0
            DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", candidate, "UInt", 14, "UInt*", &cloaked, "UInt", 4)
            if cloaked
                continue
            WinGetPos &left, &top, &width, &height, candidate
            distance := Max(left - x, x - (left + width), top - y, y - (top + height), 0)
            if distance = 0
                return candidate
            if distance < nearestDistance {
                nearest := candidate
                nearestDistance := distance
            }
        } catch TargetError {
            continue
        }
    }
    return nearest
}

ResizeBounds(left, top, width, height, edgeX, edgeY, dx, dy) {
    newWidth := Max(100, width + edgeX * dx)
    newHeight := Max(100, height + edgeY * dy)
    newLeft := edgeX = -1 ? left + width - newWidth : left
    newTop := edgeY = -1 ? top + height - newHeight : top
    return [newLeft, newTop, newWidth, newHeight]
}

ResizeEdgesAt(x, y, bounds) {
    ; Niri selects the edges once, using the outer thirds of the tile.
    relativeX := 3 * (x - bounds[1])
    relativeY := 3 * (y - bounds[2])
    sideX := relativeX < bounds[3] ? -1 : (relativeX > 2 * bounds[3] ? 1 : 0)
    sideY := relativeY < bounds[4] ? -1 : (relativeY > 2 * bounds[4] ? 1 : 0)
    return [sideX, sideY]
}

RequestResize(hwnd, bounds) {
    ; SWP_ASYNCWINDOWPOS | SWP_NOACTIVATE | SWP_NOZORDER
    return DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", bounds[1], "Int", bounds[2],
        "Int", bounds[3], "Int", bounds[4], "UInt", 0x4014, "Int")
}

ResizeWindowBounds(hwnd) {
    rect := Buffer(16)
    if !DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rect, "Int")
        return 0
    left := NumGet(rect, 0, "Int")
    top := NumGet(rect, 4, "Int")
    return [left, top, NumGet(rect, 8, "Int") - left, NumGet(rect, 12, "Int") - top]
}

ReadStateToken(json, &offset) {
    static pattern := '\G\s*("(?:[^"\\]|\\.)*"|[\[\]{},:]|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null)'
    if !RegExMatch(json, pattern, &match, offset)
        throw ValueError("Invalid Komorebi state",, offset)
    offset += StrLen(match[0])
    return match[1]
}

ReadStateValue(json, &offset, token := "") {
    if token = ""
        token := ReadStateToken(json, &offset)
    if token = "{" {
        fields := Map()
        key := ReadStateToken(json, &offset)
        while key != "}" {
            ReadStateToken(json, &offset) ; Colon
            fields[SubStr(key, 2, -1)] := ReadStateValue(json, &offset)
            separator := ReadStateToken(json, &offset)
            key := separator = "," ? ReadStateToken(json, &offset) : separator
        }
        return fields
    }
    if token = "[" {
        entries := []
        item := ReadStateToken(json, &offset)
        while item != "]" {
            entries.Push(ReadStateValue(json, &offset, item))
            separator := ReadStateToken(json, &offset)
            item := separator = "," ? ReadStateToken(json, &offset) : separator
        }
        return entries
    }
    if SubStr(token, 1, 1) = '"'
        return SubStr(token, 2, -1)
    if token = "true"
        return true
    return IsNumber(token) ? Number(token) : 0
}

FindResizeTile(json, hwnd) {
    offset := 1
    state := ReadStateValue(json, &offset)
    monitors := state["monitors"]
    workspaces := monitors["elements"][monitors["focused"] + 1]["workspaces"]
    workspace := workspaces["elements"][workspaces["focused"] + 1]
    containers := workspace["containers"]
    tiles := workspace["latest_layout"]
    resizeDelta := state["resize_delta"]
    for index, container in containers["elements"] {
        members := Map()
        for window in container["windows"]["elements"]
            members[window["hwnd"]] := true
        if !members.Has(hwnd)
            continue
        if !tiles.Has(index)
            return {Tiled: true, Focused: false, Width: 0, Height: 0, Delta: resizeDelta}
        tile := tiles[index]
        topmost := true
        for other in tiles {
            if other["left"] = tile["left"] && other["top"] < tile["top"] {
                topmost := false
                break
            }
        }
        return {Tiled: true, Focused: workspace["layer"] = "Tiling" && containers["focused"] = index - 1,
            Scrolling: workspace["layout"].Has("Default") && workspace["layout"]["Default"] = "Scrolling",
            Width: tile["right"], Height: tile["bottom"], Topmost: topmost, Delta: resizeDelta, Members: members}
    }
    return {Tiled: false, Delta: 100}
}

ResizeWindowMode(hwnd) {
    reply := ReadKomorebi('{"type":"State"}')
    return reply ? FindResizeTile(reply.Text, hwnd) : {Tiled: false, Delta: 100}
}

ResizeTileFrame(hwnd, desiredWidth, desiredHeight, edgeX, edgeY, &mode, held := false) {
    if !mode.Tiled
        return false
    if mode.HasOwnProp("Socket") {
        ; The socket acknowledges layout, not delivery of an async SetWindowPos.
        ; Keep sampling the pointer, but skip stale sizes while the app catches up.
        if !WinActive(hwnd)
            return false
        if held {
            now := 0
            DllCall("QueryPerformanceCounter", "Int64*", &now)
            age := (now - mode.SentAt) * 1000 / mode.Frequency
            if mode.SentAt && age < 8
                return false
            if !DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9,
                    "Ptr", mode.Frame, "UInt", 16, "Int") {
                w := NumGet(mode.Frame, 8, "Int") - NumGet(mode.Frame, 0, "Int")
                h := NumGet(mode.Frame, 12, "Int") - NumGet(mode.Frame, 4, "Int")
                ; A minimum size or a full-height column can limit the requested
                ; dimensions. Accept progress on either axis, or retry after
                ; Komorebi live_resize's IN_FLIGHT interval. Never defer release.
                if mode.SentAt && age < 100 && w = mode.ShownW && h = mode.ShownH
                    && ((edgeX && Abs(w - mode.RequestW) > 1) || (edgeY && Abs(h - mode.RequestH) > 1))
                    return false
                mode.ShownW := w
                mode.ShownH := h
            }
        }
        if mode.Socket = -1 {
            mode.Socket := OpenKomorebiSocket()
            if mode.Socket = -1
                return false
            timeout := 180
            if DllCall("Ws2_32\setsockopt", "Ptr", mode.Socket, "Int", 0xFFFF, "Int", 0x1006,
                    "Int*", &timeout, "Int", 4, "Int") {
                DllCall("Ws2_32\closesocket", "Ptr", mode.Socket, "Int")
                mode.Socket := -1
                return false
            }
        }
        message := '{"type":"ResizeWindowEdges","content":[' hwnd ',' edgeX ',' edgeY ','
            . desiredWidth ',' desiredHeight ']}'
        if WriteKomorebi(mode.Socket, message)
            && DllCall("Ws2_32\recv", "Ptr", mode.Socket, "Ptr", mode.Ack, "Int", 1, "Int", 0, "Int") = 1 {
            if NumGet(mode.Ack, 0, "UChar") != 49
                return false
            if held {
                mode.SentAt := now
                mode.RequestW := desiredWidth
                mode.RequestH := desiredHeight
            }
            return true
        }
        ; An idle socket can expire during a long hold. Reconnect on the next
        ; sample instead of replaying an obsolete movement.
        DllCall("Ws2_32\closesocket", "Ptr", mode.Socket, "Int")
        mode.Socket := -1
        return false
    }
    if !mode.Focused || !mode.Members.Has(WinExist("A")) {
        current := ResizeWindowMode(hwnd)
        if !current.Tiled || !current.Focused
            return false
        mode := current
    }
    commands := ""
    for axis in [1, 2] {
        edge := axis = 1 ? edgeX : edgeY
        amount := axis = 1 ? desiredWidth - mode.Width : desiredHeight - mode.Height
        if !edge || Abs(amount) < 2
            continue
        direction := axis = 1 ? (edge < 0 ? "Left" : "Right") : (edge < 0 ? "Up" : "Down")
        sizing := amount > 0 ? "Increase" : "Decrease"
        commands .= '{"type":"ResizeDelta","content":' Abs(amount) * 2 '}`n'
            . '{"type":"ResizeWindowEdge","content":["' direction '","' sizing '"]}`n'
    }
    if commands = ""
        return true
    commands .= '{"type":"ResizeDelta","content":' mode.Delta '}`n'
        . '{"type":"State"}'
    reply := ReadKomorebi(commands)
    if !reply || reply.Text = "" {
        ; A timed-out step may still have landed. Read the actual tile before retrying.
        mode.Focused := false
        return false
    }
    mode := FindResizeTile(reply.Text, hwnd)
    return mode.Tiled
}

PauseResizeAnimations() {
    global resizeAnimationsPaused
    resizeAnimationsPaused := true
    ReadKomorebi('{"type":"Animation","content":[false,null]}')
}

ResumeResizeAnimations(*) {
    global resizeAnimationsPaused
    if resizeAnimationsPaused {
        resizeAnimationsPaused := false
        SendKomorebi('{"type":"Animation","content":[true,null]}')
    }
}

WaitForResize(hwnd, bounds, timeout) {
    ; Let the last posted size land before Komorebi reads the rectangle at drag end.
    deadline := DllCall("GetTickCount64", "UInt64") + timeout
    while current := ResizeWindowBounds(hwnd) {
        if Abs(current[1] - bounds[1]) <= 2 && Abs(current[2] - bounds[2]) <= 2
            && Abs(current[3] - bounds[3]) <= 2 && Abs(current[4] - bounds[4]) <= 2
            return true
        if DllCall("GetTickCount64", "UInt64") >= deadline
            break
        Sleep 6
    }
    return false
}

FinishResize(hwnd, bounds) {
    if !WaitForResize(hwnd, bounds, 32) && DllCall("IsWindow", "Ptr", hwnd, "Int") && RequestResize(hwnd, bounds)
        WaitForResize(hwnd, bounds, 100)
}

ResizeWindow() {
    global draggingWindow
    if draggingWindow
        return
    MouseGetPos &startX, &startY, &underPointer
    started := false
    lastBounds := 0
    mode := 0
    draggingWindow := true
    try {
        hwnd := ResizeTarget(underPointer, startX, startY)
        if !hwnd || WinGetMinMax(hwnd) = -1 || FullscreenClient(hwnd)
            return
        initialBounds := ResizeWindowBounds(hwnd)
        if !initialBounds
            return
        edges := ResizeEdgesAt(startX, startY, initialBounds)
        edgeX := edges[1], edgeY := edges[2]
        SetWinDelay 0
        if !edgeX && !edgeY {
            if !WinActive(hwnd)
                WinActivate hwnd
            return
        }
        Loop {
            if !DllCall("IsWindow", "Ptr", hwnd, "Int")
                break
            held := GetKeyState("RButton", "P")
            MouseGetPos &x, &y
            dx := x - startX
            dy := y - startY
            if !started {
                if !(edgeX && dx) && !(edgeY && dy) {
                    if !held
                        break
                    if DllCall("dwmapi\DwmFlush", "Int") != 0
                        Sleep 8
                    continue
                }
                if WinGetMinMax(hwnd) = 1
                    WinRestore hwnd
                if !WinActive(hwnd) {
                    WinActivate hwnd
                    Sleep 24
                }
                mode := ResizeWindowMode(hwnd)
                if mode.Tiled {
                    if !mode.Width {
                        if !held
                            break
                        if DllCall("dwmapi\DwmFlush", "Int") != 0
                            Sleep 8
                        continue
                    }
                    tileWidth := mode.Width
                    tileHeight := mode.Height
                    ; Niri ignores the top edge of the topmost tile.
                    if edgeY = -1 && mode.Topmost
                        edgeY := 0
                    if !edgeX && !edgeY
                        return
                    ; The patched Scrolling command already uses live_resize::InPlace.
                    ; Retain the stock command sequence for other layouts and binaries.
                    native := false
                    if mode.Scrolling {
                        try native := ProcessGetPath("komorebi.exe") = A_ScriptDir "\bin\ponie\komorebi.exe"
                    }
                    if native {
                        mode.Socket := -1
                        mode.Ack := Buffer(1)
                        frequency := 0
                        DllCall("QueryPerformanceFrequency", "Int64*", &frequency)
                        mode.Frequency := frequency
                        mode.Frame := Buffer(16)
                        mode.SentAt := 0
                        mode.ShownW := mode.ShownH := -1
                    } else
                        PauseResizeAnimations()
                }
                origin := ResizeWindowBounds(hwnd)
                if !origin
                    break
                left := origin[1], top := origin[2], width := origin[3], height := origin[4]
                started := true
            }

            bounds := ResizeBounds(left, top, width, height, edgeX, edgeY, dx, dy)
            if !lastBounds || bounds[1] != lastBounds[1] || bounds[2] != lastBounds[2]
                || bounds[3] != lastBounds[3] || bounds[4] != lastBounds[4] {
                if mode.Tiled {
                    desiredWidth := Max(80, tileWidth + edgeX * dx)
                    desiredHeight := Max(100, tileHeight + edgeY * dy)
                    applied := ResizeTileFrame(hwnd, desiredWidth, desiredHeight, edgeX, edgeY, &mode, held)
                    if !applied && !held && mode.Tiled
                        applied := ResizeTileFrame(hwnd, desiredWidth, desiredHeight, edgeX, edgeY, &mode)
                } else {
                    applied := RequestResize(hwnd, bounds)
                }
                if applied
                    lastBounds := bounds
            }
            if !held
                break
            if DllCall("dwmapi\DwmFlush", "Int") != 0
                Sleep 8
        }
        if lastBounds && !mode.Tiled
            FinishResize(hwnd, lastBounds)
    } catch TargetError {
        ; A window can disappear during the gesture.
    } finally {
        if IsObject(mode) && mode.HasOwnProp("Socket") && mode.Socket != -1
            DllCall("Ws2_32\closesocket", "Ptr", mode.Socket, "Int")
        ResumeResizeAnimations()
        draggingWindow := false
    }
}

WinPrefixDown(key) {
    global pendingWin, winInput
    if pendingWin
        return
    pendingWin := key
    winInput.Start()
}

WinPrefixKey(ih, vk, sc) {
    global pendingWin, winForwarded, desktopBar, winGameDown
    Critical "On"
    if !pendingWin || winForwarded
        return
    key := pendingWin
    code := Format("vk{:02X}sc{:03X}", vk, sc)
    ; The hook already suppressed this key. If Win was released before
    ; its up callback ran, pass the key through without inventing Win+key.
    if !GetKeyState(key, "P") {
        WinPrefixUp(key, false)
        SendEvent "{Blind}{" code "}"
        return
    }
    ; Only the explicit Xbox shortcut sends the native chord, at level 0.
    if vk = 0x47 && !GetKeyState("Ctrl") && !GetKeyState("Alt") {
        if winGameDown
            return
        winGameDown := true
        Critical "Off"
        if GetKeyState("Shift")
            SendEvent "#g"
        else
            DesktopRequest(desktopBar, 4)
        return
    }
    ih.Stop()
    ; A second press of the same Win key can interrupt KeyWait. Only the
    ; callback that owns this chord may release it or restart the hook.
    chord := {}
    winForwarded := chord
    SetKeyDelay -1
    try {
        SendEvent "{Blind}{" key " downR}{vkE8}"
        ; Let our existing hook hotkeys see the suffix, never the synthetic Win.
        SendLevel 1
        SendEvent "{Blind}{" code " down}"
        SendLevel 0
        Critical "Off"
        ; KeyWait accepts a VK, not a combined VK/SC.
        try KeyWait Format("vk{:02X}", vk)
    } finally {
        Critical "On"
        SendLevel 0
        ; Balance the suffix even if its physical release was swallowed.
        SendEvent "{Blind}{" code " up}"
        if pendingWin = key && winForwarded == chord {
            if GetKeyState(key, "P") {
                SendEvent "{Blind}{" key " up}"
                winForwarded := false
                ih.Start()
            } else {
                WinPrefixUp(key, false)
            }
        }
    }
}

WinPrefixRelease(ih, vk, sc) {
    global winGameDown
    if vk = 0x47
        winGameDown := false
}

WinPrefixUp(key, released := true) {
    global pendingWin, winInput, winForwarded, winGameDown
    if key != pendingWin
        return
    winInput.Stop()
    winGameDown := false
    pendingWin := ""
    if winForwarded {
        winForwarded := false
        SendEvent "{Blind}{" key " up}"
    }
    if released
        DesktopWinUp(key)
}

; Leave Explorer icons, modified clicks and non-desktop surfaces alone.
DesktopBackground() {
    try {
        CoordMode "Mouse", "Screen"
        MouseGetPos &x, &y, &hwnd, &control
        cls := WinGetClass(hwnd)
        if (cls != "Progman" && cls != "WorkerW") || WinGetProcessName(hwnd) != "explorer.exe"
            return false
        ; With desktop icons hidden Explorer exposes the blank DefView itself.
        if !control || RegExMatch(control, "^SHELLDLL_DefView\d+$")
            return true
        if !RegExMatch(control, "^SysListView32\d+$")
            return false
        variant := Buffer(24, 0)
        obj := 0
        hr := DllCall("oleacc\AccessibleObjectFromPoint", "Int64", (y << 32) | (x & 0xffffffff),
            "Ptr*", &obj, "Ptr", variant, "Int")
        if obj
            ObjRelease(obj)
        background := hr = 0 && NumGet(variant, 0, "UShort") = 3 && NumGet(variant, 8, "Int") = 0
        DllCall("oleaut32\VariantClear", "Ptr", variant)
        return background
    }
    return false
}

; Win+L is reserved by Windows. The arrow and Alt+L both focus right.
#^+F11::ToggleDesktop()
; Input can evaluate these conditions while the startup code is still running.
#HotIf IsSet(desktopBar) && desktopBar
*LWin::WinPrefixDown("LWin")
*RWin::WinPrefixDown("RWin")
*LWin Up::WinPrefixUp("LWin")
*RWin Up::WinPrefixUp("RWin")
^Esc::DesktopRequest(desktopBar, 1)
#a::DesktopRequest(desktopBar, 2)
$#+r::DesktopRequest(desktopBar, 6)
; A pending Win is invisible to the regular # mouse bindings below.
#HotIf IsSet(pendingWin) && pendingWin && !winForwarded
WheelUp::WheelWorkspace("previous")
WheelDown::WheelWorkspace("next")
^WheelUp::WheelWorkspace("previous", true)
^WheelDown::WheelWorkspace("next", true)
WheelLeft::FocusColumn("Left")
WheelRight::FocusColumn("Right")
+WheelUp::FocusColumn("Left")
+WheelDown::FocusColumn("Right")
^WheelLeft::Komorebi("move left")
^WheelRight::Komorebi("move right")
^+WheelUp::Komorebi("move left")
^+WheelDown::Komorebi("move right")
MButton::DragView()
LButton::DragWindow()
RButton::ResizeWindow()
#HotIf IsSet(desktopBar) && desktopBar && DesktopBackground()
RButton::DesktopRequest(desktopBar, 5)
#HotIf IsSet(desktopBar) && desktopBar && desktopHistory
#n::DesktopRequest(desktopBar, 3)
#HotIf

#h::FocusColumn("Left")
#j::Komorebi("focus down")
#k::Komorebi("focus up")
!l::FocusColumn("Right")
#Left::FocusColumn("Left")
#Down::WheelWorkspace("next", false, false)
#Up::WheelWorkspace("previous", false, false)
#Right::FocusColumn("Right")

#^h::Komorebi("move left")
#^j::Komorebi("move down")
#^k::Komorebi("move up")
#^l::Komorebi("move right")
#^Left::Komorebi("move left")
#^Down::Komorebi("move down")
#^Up::Komorebi("move up")
#^Right::Komorebi("move right")

#u::Komorebi("cycle-workspace next")
#i::Komorebi("cycle-workspace previous")
#PgDn::Komorebi("cycle-workspace next")
#PgUp::Komorebi("cycle-workspace previous")
#^u::Komorebi("cycle-move-to-workspace next")
#^i::Komorebi("cycle-move-to-workspace previous")
#^PgDn::Komorebi("cycle-move-to-workspace next")
#^PgUp::Komorebi("cycle-move-to-workspace previous")

Loop 4 {
    workspace := A_Index - 1
    Hotkey("#^" A_Index, Komorebi.Bind("move-to-workspace " workspace))
}
Loop 10
    Hotkey("#+" Mod(A_Index, 10), MoveWindowToWorkspace.Bind(A_Index - 1))

#WheelUp::WheelWorkspace("previous")
#WheelDown::WheelWorkspace("next")
#^WheelUp::WheelWorkspace("previous", true)
#^WheelDown::WheelWorkspace("next", true)
#WheelLeft::FocusColumn("Left")
#WheelRight::FocusColumn("Right")
#+WheelUp::FocusColumn("Left")
#+WheelDown::FocusColumn("Right")
#^WheelLeft::Komorebi("move left")
#^WheelRight::Komorebi("move right")
#^+WheelUp::Komorebi("move left")
#^+WheelDown::Komorebi("move right")
#MButton::DragView()
#LButton::DragWindow()
#RButton::ResizeWindow()

#sc01a::Komorebi("consume left")
#sc01b::Komorebi("consume right")
#+sc01b::Komorebi("expel")
#+w::Komorebi("toggle-column-stack")
#c::Komorebi("center-focus")
#m::Komorebi("scrolling-layout-full-width")
#f::Komorebi("scrolling-layout-full-width")
#+f::Komorebi("toggle-monocle")
#sc00c::Komorebi("resize-axis horizontal decrease")
#sc00d::Komorebi("resize-axis horizontal increase")
#+sc00c::Komorebi("resize-axis vertical decrease")
#+sc00d::Komorebi("resize-axis vertical increase")
#^v::Komorebi("toggle-workspace-layer")
#+v::Komorebi("toggle-workspace-layer")
#+Pause::StopKomorebi()

#UseHook False
!q::Komorebi("close")
!m::Komorebi("minimize")
!t::ToggleFloating()
!1::Komorebi("focus-workspace 0")
!2::Komorebi("focus-workspace 1")
!3::Komorebi("focus-workspace 2")
!4::Komorebi("focus-workspace 3")

; Extra global shortcuts must be explicitly enabled in Settings > Keybinds.
#HotIf ExtendedWorkspaceKeys()
!5::Komorebi("focus-workspace 4")
#^5::Komorebi("move-to-workspace 4")
!6::Komorebi("focus-workspace 5")
#^6::Komorebi("move-to-workspace 5")
!7::Komorebi("focus-workspace 6")
#^7::Komorebi("move-to-workspace 6")
!8::Komorebi("focus-workspace 7")
#^8::Komorebi("move-to-workspace 7")
!9::Komorebi("focus-workspace 8")
#^9::Komorebi("move-to-workspace 8")
!0::Komorebi("focus-workspace 9")
#^0::Komorebi("move-to-workspace 9")
#HotIf
