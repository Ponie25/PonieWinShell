param(
    [Parameter(Mandatory)][ValidateSet('Check','Prepare','Install','Restore','Remove','Test')][string]$Mode,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Shell,
    [switch]$RequireUpgrade
)
$ErrorActionPreference = 'Stop'
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot;$PSHOME"
$env:PSModulePath = "$PSHOME\Modules"
$log = Join-Path $env:LOCALAPPDATA 'PonieWinShell-setup.log'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$sid = $identity.User.Value
$wm = "$Root\Komorebi"
$ahk = "$wm\bin\AutoHotkey64.exe"
$rust = "$Shell\PonieShell.exe"
$marker = "$Root\owner.sid"
$owner = 'PonieWinShell Setup 9e422ed8-f654-498c-8301-229059605507'
$names = @('PonieShell - Komorebi and AHK','PonieShell')
$paths = @($ahk,$rust)
$created = @()
$transaction = Join-Path $PSScriptRoot 'upgrade.id'
$upgrading = $false

function New-StartupDefinition($name,$exe,$arguments,$cwd,$level) {
    $task = $service.NewTask(0)
    $task.RegistrationInfo.Source = $owner
    $task.RegistrationInfo.URI = '\' + $name
    $task.Principal.UserId = $sid
    $task.Principal.LogonType = 3
    $task.Principal.RunLevel = $level
    $task.Settings.Priority = 1
    $task.Settings.DisallowStartIfOnBatteries = $false
    $task.Settings.StopIfGoingOnBatteries = $false
    $task.Settings.ExecutionTimeLimit = 'PT0S'
    $task.Settings.MultipleInstances = 2
    $trigger = $task.Triggers.Create(9)
    $trigger.UserId = $sid
    $trigger.Enabled = $true
    $action = $task.Actions.Create(0)
    $action.Path = $exe
    $action.Arguments = $arguments
    $action.WorkingDirectory = $cwd
    return $task
}
function Get-InstalledProcess([string]$exe) {
    Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($exe)) -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $exe }
}
function Remove-OwnedStartup($indexes) {
    foreach ($i in $indexes) {
        $task = $folder.GetTasks(1) | Where-Object Name -EQ $names[$i]
        if (!$task) { continue }
        if ($task.Definition.RegistrationInfo.Source -ne $owner -or
            $task.Definition.Actions.Item(1).Path -ne $paths[$i]) {
            throw "Unrecognized task $($names[$i]). No changes made to this task."
        }
        $folder.DeleteTask($names[$i],0)
    }
    Stop-InstalledStack
}

function Test-OwnedUpgrade($tasks, $version) {
    if ($version -notin '1.1.0','1.2.0','1.3.0','1.3.1','1.3.2','1.4.0','1.4.1' -or $tasks.Count -ne 2) { return $false }
    foreach ($i in 0,1) {
        $item = @($tasks | Where-Object Name -eq $names[$i])
        if ($item.Count -ne 1) { return $false }
        $def = $item[0].Definition
        # The COM getter may return an ambiguous short name. Task XML keeps the SID.
        $user = ([xml]$def.XmlText).Task.Principals.Principal.UserId
        if ($user -ne $sid) {
            try { $user = ([Security.Principal.NTAccount]$user).Translate([Security.Principal.SecurityIdentifier]).Value }
            catch { return $false }
        }
        $expected = if ($i -eq 0) { '"' + $wm + '\niri-hotkeys.ahk"' } else { 'shell --autostart' }
        if ($def.RegistrationInfo.Source -ne $owner -or $user -ne $sid -or
            $def.Actions.Count -ne 1 -or $def.Actions.Item(1).Path -ne $paths[$i] -or
            $def.Actions.Item(1).Arguments -ne $expected -or $def.Principal.RunLevel -ne (1-$i) -or
            $def.Settings.Priority -ne 1 -or !$def.Settings.Enabled) { return $false }
    }
    return $true
}

function Confirm-Installation {
    $tasks = @($folder.GetTasks(1) | Where-Object { $names -contains $_.Name })
    $links = Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter '*.lnk' |
        Where-Object BaseName -Match '^(Komorebi|PonieShell)'
    if ($links) { throw 'Move conflicting startup shortcuts before installing.' }
    $entry = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{9E422ED8-F654-498C-8301-229059605507}_is1' -ErrorAction SilentlyContinue
    $active = @(Get-Process komorebi,PonieShell -ErrorAction SilentlyContinue)
    if (!$entry -and !$tasks.Count -and !$active.Count -and !(Test-Path -LiteralPath $Root) -and !(Test-Path -LiteralPath $Shell)) { return $false }
    if (!$entry -or $entry.InstallLocation.TrimEnd('\') -ne $Root -or
        !(Test-Path -LiteralPath $marker -PathType Leaf) -or (Get-Content -LiteralPath $marker -Raw).Trim() -ne $sid -or
        !(Test-OwnedUpgrade $tasks $entry.DisplayVersion)) {
        throw 'Only an existing Setup installation owned by this account can be upgraded.'
    }
    foreach ($file in $Root,$wm,$Shell,$rust,$ahk,"$wm\komorebi.json","$wm\niri-hotkeys.ahk","$Root\startup.ps1") {
        if ((Get-Item -LiteralPath $file -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected link at $file"
        }
    }
    foreach ($p in $active) {
        if ($p.SessionId -ne $session -or $p.Path -notin $rust,"$wm\bin\komorebi.exe","$wm\bin\ponie\komorebi.exe") {
            throw 'Another session or a separate Komorebi/PonieShell is running.'
        }
    }
    if ((Get-InstalledProcess "$Shell\tools\ffmpeg.exe") -or (Get-InstalledProcess "$env:LOCALAPPDATA\PonieShell\tools\ffmpeg.exe")) {
        throw 'Finish recording or exporting before upgrading.'
    }
    if ([version](Get-Content -LiteralPath "$Shell\VERSION" -Raw).Trim() -gt [version]'1.4.1') {
        throw 'A newer shell is already installed.'
    }
    return $true
}

function Stop-InstalledStack {
    foreach ($exe in $paths) {
        foreach ($p in Get-InstalledProcess $exe) {
            $p.Kill()
            if (!$p.WaitForExit(8000)) { throw 'Please close PonieShell and retry.' }
        }
    }
    $managed = @(Get-InstalledProcess "$wm\bin\ponie\komorebi.exe") + @(Get-InstalledProcess "$wm\bin\komorebi.exe")
    if ($managed.Count -and (Test-Path "$wm\bin\komorebic.exe")) {
        & "$wm\bin\komorebic.exe" stop
        foreach ($p in $managed) { if (!$p.WaitForExit(8000)) { throw 'Please close Komorebi and retry.' } }
    }
}

function Save-Installation($stamp) {
    $coreBackup = "$Root-backup-$stamp"
    $userBackup = "$Shell-backup-$stamp"
    if ((Test-Path -LiteralPath $coreBackup) -or (Test-Path -LiteralPath $userBackup)) { throw 'Backup path exists.' }
    [void][IO.Directory]::CreateDirectory($coreBackup)
    Copy-Item -LiteralPath "$Root\startup.ps1" -Destination $coreBackup
    [IO.File]::WriteAllText($transaction,$stamp)
    Stop-InstalledStack
    [IO.Directory]::Move($wm,"$coreBackup\Komorebi")
    [IO.Directory]::Move($Shell,$userBackup)
    Add-Content -LiteralPath $log -Value "Previous installation saved in $coreBackup and $userBackup"
}

function Restore-Installation($stamp) {
    $coreBackup = "$Root-backup-$stamp"
    $userBackup = "$Shell-backup-$stamp"
    if (!(Test-Path -LiteralPath "$coreBackup\startup.ps1")) { throw 'Missing upgrade backup.' }
    Stop-InstalledStack
    foreach ($path in $wm,$Shell) {
        $source = if ($path -eq $wm) { "$coreBackup\Komorebi" } else { $userBackup }
        if (Test-Path -LiteralPath $source) {
            if (Test-Path -LiteralPath $path) { [IO.Directory]::Move($path,"$path-failed-$stamp") }
            [IO.Directory]::Move($source,$path)
        }
    }
    Copy-Item -LiteralPath "$coreBackup\startup.ps1" -Destination "$Root\startup.ps1" -Force
    foreach ($name in $names) { [void]$folder.GetTask($name).Run($null) }
    Remove-Item -LiteralPath $transaction
    Add-Content -LiteralPath $log -Value 'Restored previous installation.'
}

try {
    $service = New-Object -ComObject 'Schedule.Service'
    $service.Connect()
    $folder = $service.GetFolder('\')
    if ($Mode -ne 'Test') {
        if ($Root -ne "$env:ProgramFiles\PonieWinShell" -or $Shell -ne "$env:LOCALAPPDATA\Programs\PonieWinShell") {
            throw 'Unexpected installation folder.'
        }
        $session = (Get-Process -Id $PID).SessionId
        $explorer = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$session" | Select-Object -First 1
        if (!$explorer -or (Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid).Sid -ne $sid) {
            throw 'Use a Windows administrator account and accept UAC with that same account.'
        }
    }
    if ($Mode -eq 'Remove') {
        if ((Get-Content -LiteralPath $marker -Raw).Trim() -ne $sid) { throw 'Uninstall as the original user.' }
        Remove-OwnedStartup @(0,1)
        Remove-Item -LiteralPath $marker
        exit 0
    }
    if ($Mode -in 'Check','Prepare') {
        $existing = Confirm-Installation
        if ($RequireUpgrade -and !$existing) { throw 'Update Center requires an existing Setup installation.' }
        if ($Mode -eq 'Prepare' -and $existing) {
            Save-Installation ([Guid]::NewGuid().ToString('N'))
        }
        exit 0
    }
    if ($Mode -in 'Install','Restore' -and (Test-Path -LiteralPath $transaction)) {
        $upgrading = $true
        $stamp = [IO.File]::ReadAllText($transaction)
        if ($stamp -notmatch '^[0-9a-f]{32}$') { throw 'Invalid upgrade transaction.' }
        if ($Mode -eq 'Restore') {
            Restore-Installation $stamp
            exit 0
        }
        # Only replace an untouched legacy Setup preset. Reconstruct it from
        # the new one using the same Windows PowerShell serializer as build-wm.
        $previous = "$Root-backup-$stamp\Komorebi\komorebi.json"
        $preset = [IO.File]::ReadAllText("$wm\komorebi.json") | ConvertFrom-Json
        $preset.PSObject.Properties.Remove('tray_and_multi_window_applications')
        $legacy = @([ordered]@{kind='Exe'; id='GenshinImpact.exe'; matching_strategy='Equals'})
        $preset.manage_rules = $legacy
        $preset.floating_applications = $legacy
        if ([IO.File]::ReadAllText($previous).Trim() -cne ($preset | ConvertTo-Json -Depth 32).Trim()) {
            Copy-Item -LiteralPath $previous -Destination "$wm\komorebi.json" -Force
        }
    }
    if ($Mode -eq 'Restore') { exit 0 }
    if ($RequireUpgrade -and $Mode -eq 'Install' -and !$upgrading) {
        throw 'Missing Setup upgrade transaction.'
    }
    if ((Get-FileHash -LiteralPath "$Shell\tools\ffmpeg.exe").Hash -ne '3256173F3F8BFFD7DF12227C68ADF68025EDB1832273A9530688A7BB1ED8EDEC') {
        throw 'The bundled FFmpeg is missing or invalid.'
    }
    foreach ($file in $ahk,$rust,"$wm\bin\ponie\komorebi.exe","$wm\bin\komorebic.exe","$wm\bin\komorebic-no-console.exe","$wm\niri-hotkeys.ahk","$wm\applications.json") {
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $file" }
    }
    & "$wm\bin\komorebic.exe" check -k "$wm\komorebi.json"
    if ($LASTEXITCODE) { throw 'Invalid Komorebi configuration.' }
    $definitions = @(
        (New-StartupDefinition $names[0] $ahk ('"' + $wm + '\niri-hotkeys.ahk"') $wm 1)
        (New-StartupDefinition $names[1] $rust 'shell --autostart' $Shell 0)
    )
    if ($Mode -eq 'Test') {
        foreach ($task in $definitions) { Write-Output $task.XmlText }
        exit 0
    }
    if (!$upgrading) {
        if (Test-Path -LiteralPath $marker) { throw 'Unrecognized existing marker.' }
        [IO.File]::WriteAllText($marker,$sid)
        $wroteMarker = $true
        foreach ($i in 0,1) {
            # TASK_CREATE, never TASK_CREATE_OR_UPDATE.
            $task = $folder.RegisterTaskDefinition($names[$i],$definitions[$i],2,$sid,$null,3,$null)
            $created += $i
            if ($task.Definition.Settings.Priority -ne 1 -or $task.Definition.Principal.RunLevel -ne (1-$i)) {
                throw "Task verification failed for $($names[$i])"
            }
        }
    }
    foreach ($name in $names) { [void]$folder.GetTask($name).Run($null) }
    for ($i = 0; $i -lt 45; $i++) {
        Start-Sleep -Seconds 1
        if ((Get-InstalledProcess $ahk) -and (Get-InstalledProcess $rust) -and
            ((Get-InstalledProcess "$wm\bin\ponie\komorebi.exe") -or (Get-InstalledProcess "$wm\bin\komorebi.exe"))) {
            Add-Content -LiteralPath $log -Value 'Both logon tasks and all three applications started.'
            exit 0
        }
    }
    throw 'Startup failed. Check Windows Task Scheduler and application control settings.'
} catch {
    $message = $_.Exception.Message
    if ($Mode -eq 'Install' -and $wroteMarker) {
        if ($created.Count) { Remove-OwnedStartup $created }
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
    }
    Add-Content -LiteralPath $log -Value $message
    Write-Host $message
    exit 1
}
