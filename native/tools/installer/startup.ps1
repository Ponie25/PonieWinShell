param(
    [Parameter(Mandatory)][ValidateSet('Check','Install','Remove','Test')][string]$Mode,
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Shell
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
    foreach ($exe in $paths) { Get-InstalledProcess $exe | Stop-Process -Force }
    $managed = @(Get-InstalledProcess "$wm\bin\ponie\komorebi.exe") + @(Get-InstalledProcess "$wm\bin\komorebi.exe")
    if ($managed.Count -and (Test-Path "$wm\bin\komorebic.exe")) {
        & "$wm\bin\komorebic.exe" stop
        foreach ($p in $managed) { if (!$p.WaitForExit(8000)) { throw 'Please close Komorebi and retry.' } }
    }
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
    if ($Mode -eq 'Check') {
        $conflicts = $folder.GetTasks(1) | Where-Object { $names -contains $_.Name }
        $links = Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter '*.lnk' |
            Where-Object BaseName -Match '^(Komorebi|PonieShell)'
        if ($conflicts -or $links -or (Get-Process komorebi,PonieShell -ErrorAction SilentlyContinue)) {
            throw 'An existing Komorebi or PonieShell installation is active or has startup entries.'
        }
        if ((Test-Path -LiteralPath $Root) -or (Test-Path -LiteralPath $Shell)) {
            throw 'Installation directory already exists. Back it up and move it first.'
        }
        exit 0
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
    [IO.File]::WriteAllText($marker,$sid)
    foreach ($i in 0,1) {
        # TASK_CREATE, never TASK_CREATE_OR_UPDATE.
        $task = $folder.RegisterTaskDefinition($names[$i],$definitions[$i],2,$sid,$null,3,$null)
        $created += $i
        if ($task.Definition.Settings.Priority -ne 1 -or $task.Definition.Principal.RunLevel -ne (1-$i)) {
            throw "Task verification failed for $($names[$i])"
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
    if ($Mode -eq 'Install') {
        if ($created.Count) { Remove-OwnedStartup $created }
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
    }
    Add-Content -LiteralPath $log -Value $message
    Write-Host $message
    exit 1
}
