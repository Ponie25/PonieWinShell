# Stage a copy only. The active AHK script, its process and autostart are never touched.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$Source = "$env:LOCALAPPDATA\Programs\KomorebiNightly\niri-hotkeys.ahk"
)
$ErrorActionPreference = 'Stop'
$sourceFile = (Resolve-Path -LiteralPath $Source).Path
$target = [IO.Path]::GetFullPath($Destination)
if ((Split-Path $sourceFile) -eq (Split-Path $target)) { throw 'Choose a separate staging directory.' }
$bytes = [IO.File]::ReadAllBytes($sourceFile)
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$body = $utf8.GetString($bytes)
if ($body.Contains('PonieShell Overview ahk_exe PonieShell.exe')) { throw 'Native Overview binding already present.' }
$anchor = '    overview := moveWindow ? 0 : WinExist("PonieShell Overview ahk_exe pythonw.exe")'
if ([regex]::Matches($body, [regex]::Escape($anchor)).Count -ne 1) { throw 'Unexpected Overview binding.' }
$newline = if ($body.Contains("`r`n")) { "`r`n" } else { "`n" }
$extra = '    if !moveWindow && !overview' + $newline + '        overview := WinExist("PonieShell Overview ahk_exe PonieShell.exe")'
$staged = $body.Replace($anchor, $anchor + $newline + $extra)
$dispatch = 'Komorebi(command, *) {'
if ([regex]::Matches($body, [regex]::Escape($dispatch)).Count -ne 1 -or
    !$body.Contains('ReadStateValue(json, &offset, token := "")') -or
    $body.Contains('CanAdvanceWorkspace(')) { throw 'Unexpected workspace dispatch.' }
$guard = @'
CanAdvanceWorkspace(workspaces) {
    ; Match the Rust backend. Visiting the spare alone never allocates another.
    spaces := workspaces["elements"]
    current := workspaces["focused"] + 1
    if current >= spaces.Length
        return false
    Loop spaces.Length - current + 1 {
        ws := spaces[spaces.Length - A_Index + 1]
        floats := ws["floating_windows"]
        if ws["containers"]["elements"].Length || ws["monocle_container"] || ws["maximized_window"]
            || (floats is Array ? floats.Length : floats["elements"].Length)
            return true
    }
    return false
}

Komorebi(command, *) {
    if command = "cycle-workspace next" || command = "cycle-move-to-workspace next" {
        try {
            reply := ReadKomorebi('{"type":"State"}')
            offset := 1
            monitors := ReadStateValue(reply.Text, &offset)["monitors"]
            monitor := monitors["elements"][monitors["focused"] + 1]
            if !CanAdvanceWorkspace(monitor["workspaces"])
                return 0
        } catch {
            ; Keep the original dispatch if Komorebi is reconnecting.
        }
    }
'@
$guard = $guard.Replace("`r`n", "`n").Replace("`n", $newline)
$staged = $staged.Replace($dispatch, $guard)
$stream = [IO.File]::Open($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
try {
    $out = $utf8.GetBytes($staged)
    $stream.Write($out, 0, $out.Length)
} finally { $stream.Dispose() }
if ($utf8.GetString([IO.File]::ReadAllBytes($target)).Replace($guard, $dispatch).Replace($newline + $extra, '') -cne $body) {
    throw 'Unexpected change outside Overview and workspace navigation.'
}
Get-FileHash -LiteralPath $sourceFile, $target
