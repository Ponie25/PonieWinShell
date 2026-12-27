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
$legacyWm = "$env:ProgramFiles\PonieShell\r3-horizontal-v2\Komorebi"
$legacyFlag = Join-Path $PSScriptRoot 'upgrade.r3'
$release = [version]'1.6.0'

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

function Test-OwnedUpgrade($tasks, $version, $previousWm = $wm) {
    $legacy = $previousWm -eq $legacyWm
    if ($version -notin '1.1.0','1.2.0','1.3.0','1.3.1','1.3.2','1.4.0','1.4.1','1.5.0','1.6.0' -or $tasks.Count -ne 2) { return $false }
    $expectedPaths = @("$previousWm\bin\AutoHotkey64.exe",$rust)
    $workingDirs = @($previousWm,$Shell)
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
        $expected = if ($i -eq 0) { '"' + $previousWm + '\niri-hotkeys.ahk"' } else { 'shell --autostart' }
        if ($legacy) {
            if ($def.RegistrationInfo.Source -or $def.Principal.LogonType -ne 3 -or
                $def.Actions.Item(1).WorkingDirectory -ne $workingDirs[$i]) { return $false }
        } elseif ($def.RegistrationInfo.Source -ne $owner) { return $false }
        if ($user -ne $sid -or $def.Actions.Count -ne 1 -or $def.Actions.Item(1).Path -ne $expectedPaths[$i] -or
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
    $version = (Get-Content -LiteralPath "$Shell\VERSION" -Raw).Trim()
    $previousWm = $wm
    $files = @($Root,"$Root\startup.ps1")
    if (!$entry -and !(Test-Path -LiteralPath $Root) -and (Test-Path -LiteralPath $legacyWm)) {
        $previousWm = $legacyWm
        if (!(Test-OwnedUpgrade $tasks $version $previousWm)) {
            throw 'Unrecognized legacy tasks. No tasks or applications changed.'
        }
        $files = @("$env:ProgramFiles\PonieShell","$env:ProgramFiles\PonieShell\r3-horizontal-v2",
            "$previousWm\bin\ponie","$previousWm\bin\ponie\komorebi.exe")
    } elseif (!$entry -or $entry.InstallLocation.TrimEnd('\') -ne $Root -or
        !(Test-Path -LiteralPath $marker -PathType Leaf) -or (Get-Content -LiteralPath $marker -Raw).Trim() -ne $sid -or
        !(Test-OwnedUpgrade $tasks $entry.DisplayVersion)) {
        throw 'Only an installation owned by this account can be upgraded.'
    }
    $files += @($previousWm,$Shell,$rust,"$previousWm\bin","$previousWm\bin\AutoHotkey64.exe",
        "$previousWm\bin\komorebic.exe","$previousWm\komorebi.json","$previousWm\niri-hotkeys.ahk","$previousWm\applications.json")
    foreach ($file in $files) {
        if ((Get-Item -LiteralPath $file -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected link at $file"
        }
    }
    foreach ($p in $active) {
        if ($p.SessionId -ne $session -or $p.Path -notin $rust,"$previousWm\bin\komorebi.exe","$previousWm\bin\ponie\komorebi.exe") {
            throw 'Another session or a separate Komorebi/PonieShell is running.'
        }
    }
    if ((Get-InstalledProcess "$Shell\tools\ffmpeg.exe") -or (Get-InstalledProcess "$env:LOCALAPPDATA\PonieShell\tools\ffmpeg.exe")) {
        throw 'Finish recording or exporting before upgrading.'
    }
    if ([version]$version -gt $release) {
        throw 'A newer shell is already installed.'
    }
    return $previousWm
}

function Stop-InstalledStack($dir = $wm) {
    # Stop the subscriber before its pipe disappears. Only stop this installation.
    foreach ($exe in $rust,"$dir\bin\AutoHotkey64.exe") {
        foreach ($p in Get-InstalledProcess $exe) {
            $p.Kill()
            if (!$p.WaitForExit(8000)) { throw "Please close $exe and retry." }
        }
    }
    $managed = @(Get-InstalledProcess "$dir\bin\ponie\komorebi.exe") + @(Get-InstalledProcess "$dir\bin\komorebi.exe")
    if ($managed.Count) {
        if (@(Get-Process komorebi -ErrorAction SilentlyContinue).Count -ne 1) { throw 'Unexpected Komorebi session.' }
        # Send only the normal IPC Stop command. komorebic stop can force-kill
        # before the old window manager finishes writing komorebi.state.json.
        $cli = if (Test-Path -LiteralPath "$PSScriptRoot\payload\bin\komorebic.exe") {
            "$PSScriptRoot\payload\bin\komorebic.exe"
        } else { "$dir\bin\komorebic.exe" }
        $client = Start-Process -FilePath $cli -ArgumentList 'stop --graceful' -WindowStyle Hidden -PassThru
        if (!$client.WaitForExit(12000) -or !$managed[0].WaitForExit(8000)) { throw 'Komorebi did not stop.' }
    }
}

function Test-WindowManager($dir, $requireProtocol) {
    if (!(Get-InstalledProcess "$dir\bin\ponie\komorebi.exe") -and !(Get-InstalledProcess "$dir\bin\komorebi.exe")) { return $false }
    $probe = New-Object Diagnostics.Process
    $probe.StartInfo.FileName = "$dir\bin\komorebic.exe"
    $probe.StartInfo.Arguments = 'state'
    $probe.StartInfo.WorkingDirectory = $dir
    $probe.StartInfo.UseShellExecute = $false
    $probe.StartInfo.CreateNoWindow = $true
    $probe.StartInfo.RedirectStandardOutput = $true
    $probe.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    try {
        [void]$probe.Start()
        $read = $probe.StandardOutput.ReadToEndAsync()
        if (!$probe.WaitForExit(2000)) { $probe.Kill(); return $false }
        if ($probe.ExitCode -or !$read.Wait(1000)) { return $false }
        $state = $read.Result | ConvertFrom-Json
        return ($state.monitors.elements.Count -gt 0 -and (!$requireProtocol -or $state.ponie_protocol -eq 1))
    } catch { return $false }
    finally { $probe.Dispose() }
}

function Start-InstalledStack($dir, $requireProtocol) {
    $hotkeys = "$dir\bin\AutoHotkey64.exe"
    if (!(Get-InstalledProcess $hotkeys)) { [void]$folder.GetTask($names[0]).Run($null) }
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    do {
        Start-Sleep -Milliseconds 500
        if ((Get-InstalledProcess $hotkeys) -and (Test-WindowManager $dir $requireProtocol)) {
            Add-Content -LiteralPath $log -Value 'Komorebi IPC ready. Starting PonieShell.'
            if (!(Get-InstalledProcess $rust)) { [void]$folder.GetTask($names[1]).Run($null) }
            $ready = 0
            do {
                Start-Sleep -Milliseconds 500
                $shellProcess = Get-InstalledProcess $rust
                if ($shellProcess -and $shellProcess.MainWindowHandle -ne 0 -and $shellProcess.Responding) {
                    $ready++
                    if ($ready -ge 6 -and (Get-InstalledProcess $hotkeys) -and (Test-WindowManager $dir $requireProtocol)) {
                        Add-Content -LiteralPath $log -Value 'PonieShell is responding and Komorebi IPC is ready.'
                        return
                    }
                } else { $ready = 0 }
            } while ([DateTime]::UtcNow -lt $deadline)
            throw 'PonieShell failed to respond after startup.'
        }
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Komorebi IPC did not become ready.'
}

function Copy-PreviousSettings($source,$destination) {
    # Preserve unknown keys, the original encoding and JSON formatting.
    foreach ($file in 'komorebi.json','applications.json') {
        Copy-Item -LiteralPath "$source\$file" -Destination "$destination\$file" -Force
    }
    if ($source -eq $legacyWm) {
        $path = "$destination\komorebi.json"
        $text = [IO.File]::ReadAllText($path)
        $previous = "$source\applications.json".Replace('\','\\')
        $next = "$destination\applications.json".Replace('\','\\')
        if ($text.Contains($previous)) {
            [IO.File]::WriteAllText($path,$text.Replace($previous,$next))
        }
    }
    # Upgrade only known stock scripts. Keep custom hotkeys byte for byte.
    $shipped = @(
        'DDA96AE59688316B2EA2FD57B198A0A7C987C314990AAA5ADF1A3D2F71305A1D',
        'B2D2F87339D1579553B3BCD3665AA537D61FE34D1DCE97F73625E83A31CBBBEE',
        '5D478B353388D5099E3B697A1633F65EA94F2B70F5645EA3826F7F0E554F068A',
        'DC16413FF231B548622FCC8C7F508912B7E765CD6982904A66D182D11FD25CC9'
    )
    if ((Get-FileHash -LiteralPath "$source\niri-hotkeys.ahk").Hash -notin $shipped) {
        Copy-Item -LiteralPath "$source\niri-hotkeys.ahk" -Destination "$destination\niri-hotkeys.ahk" -Force
        Add-Content -LiteralPath $log -Value 'Kept custom hotkey script.'
    }
}

function Save-Installation($stamp, $previousWm) {
    $coreBackup = "$Root-backup-$stamp"
    $userBackup = "$Shell-backup-$stamp"
    if ((Test-Path -LiteralPath $coreBackup) -or (Test-Path -LiteralPath $userBackup)) { throw 'Backup path exists.' }
    [void][IO.Directory]::CreateDirectory($coreBackup)
    if ($previousWm -eq $legacyWm) {
        foreach ($i in 0,1) {
            [IO.File]::WriteAllText("$coreBackup\task$i.xml",$folder.GetTask($names[$i]).Xml)
        }
        [IO.File]::WriteAllText($legacyFlag,$stamp)
    } else {
        Copy-Item -LiteralPath "$Root\startup.ps1" -Destination $coreBackup
    }
    [IO.File]::WriteAllText($transaction,$stamp)
    Stop-InstalledStack $previousWm
    # The r3 installation stays intact in its original protected folder.
    if ($previousWm -eq $wm) { [IO.Directory]::Move($wm,"$coreBackup\Komorebi") }
    [IO.Directory]::Move($Shell,$userBackup)
    Add-Content -LiteralPath $log -Value "Previous installation saved in $coreBackup and $userBackup"
}

function Restore-Installation($stamp) {
    $coreBackup = "$Root-backup-$stamp"
    $userBackup = "$Shell-backup-$stamp"
    if ($migrating) {
        if (!(Test-Path -LiteralPath "$coreBackup\task1.xml")) { throw 'Missing legacy task backup.' }
    } elseif (!(Test-Path -LiteralPath "$coreBackup\startup.ps1")) { throw 'Missing upgrade backup.' }
    Stop-InstalledStack
    foreach ($path in $wm,$Shell) {
        $source = if ($path -eq $wm) { "$coreBackup\Komorebi" } else { $userBackup }
        if (Test-Path -LiteralPath $source) {
            if (Test-Path -LiteralPath $path) { [IO.Directory]::Move($path,"$path-failed-$stamp") }
            [IO.Directory]::Move($source,$path)
        }
    }
    if ($migrating) {
        foreach ($i in 0,1) {
            $xml = [IO.File]::ReadAllText("$coreBackup\task$i.xml")
            [void]$folder.RegisterTask($names[$i],$xml,4,$sid,$null,3,$null)
        }
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
        Start-InstalledStack $legacyWm $false
    } else {
        Copy-Item -LiteralPath "$coreBackup\startup.ps1" -Destination "$Root\startup.ps1" -Force
        Start-InstalledStack $wm $false
    }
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
            Save-Installation ([Guid]::NewGuid().ToString('N')) $existing
        }
        exit 0
    }
    if ($Mode -in 'Install','Restore' -and (Test-Path -LiteralPath $transaction)) {
        $upgrading = $true
        $stamp = [IO.File]::ReadAllText($transaction)
        if ($stamp -notmatch '^[0-9a-f]{32}$') { throw 'Invalid upgrade transaction.' }
        $migrating = (Test-Path -LiteralPath $legacyFlag) -and [IO.File]::ReadAllText($legacyFlag) -eq $stamp
        if ($Mode -eq 'Restore') {
            Restore-Installation $stamp
            exit 0
        }
        $oldWm = if ($migrating) { $legacyWm } else { "$Root-backup-$stamp\Komorebi" }
        Copy-PreviousSettings $oldWm $wm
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
    if (!$upgrading -or $migrating) {
        if (Test-Path -LiteralPath $marker) { throw 'Unrecognized existing marker.' }
        [IO.File]::WriteAllText($marker,$sid)
        $wroteMarker = $true
        foreach ($i in 0,1) {
            # Only update the exact legacy pair checked before the stop.
            $flags = if ($migrating) { 4 } else { 2 }
            $task = $folder.RegisterTaskDefinition($names[$i],$definitions[$i],$flags,$sid,$null,3,$null)
            $created += $i
            if ($task.Definition.Settings.Priority -ne 1 -or $task.Definition.Principal.RunLevel -ne (1-$i)) {
                throw "Task verification failed for $($names[$i])"
            }
        }
    }
    Start-InstalledStack $wm $true
} catch {
    $message = $_.Exception.Message
    if ($Mode -eq 'Install' -and $wroteMarker -and !$migrating) {
        if ($created.Count) { Remove-OwnedStartup $created }
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
    }
    Add-Content -LiteralPath $log -Value $message
    Write-Host $message
    exit 1
}
