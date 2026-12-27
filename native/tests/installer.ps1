# Windows PowerShell 5.1. Exercise the real installer functions without
# registering tasks, stopping processes or writing to either installation.
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot '..\tools\installer\startup.ps1'
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path $script).Path,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw $errors[0] }
foreach ($fn in $ast.FindAll({param($a) $a -is [Management.Automation.Language.FunctionDefinitionAst]},$false)) {
    if ($fn.Name -in 'New-StartupDefinition','Test-OwnedUpgrade','Copy-PreviousSettings','Save-Installation','Restore-Installation') {
        . ([scriptblock]::Create($fn.Extent.Text))
    }
}
$testDir = Join-Path ([IO.Path]::GetTempPath()) ('ponie-upgrade-' + [guid]::NewGuid().ToString('N'))
$Root = "$testDir\Core"
$Shell = "$testDir\Shell"
$wm = "$Root\Komorebi"
$legacyWm = "$testDir\Legacy\Komorebi"
$rust = "$Shell\PonieShell.exe"
$transaction = "$testDir\upgrade.id"
$legacyFlag = "$testDir\upgrade.r3"
$log = "$testDir\test.log"
$marker = "$Root\owner.sid"
$owner = 'Test Installer'
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$names = @('test wm','test shell')
$service = New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder = New-Object PSObject
$folder | Add-Member ScriptMethod GetTask {param($name) [pscustomobject]@{Xml="snapshot-$name"}}
$folder | Add-Member ScriptMethod RegisterTask {
    param($name,$xml,$flags)
    if ($xml -ne "snapshot-$name" -or $flags -ne 4) { throw 'Unexpected task restore' }
    $script:restored++
}
function Stop-InstalledStack($dir) { $script:stopped = $true }
function Start-InstalledStack($dir,$protocol) { $script:restarted = $dir }
try {
    foreach ($dir in $wm,$Shell,$legacyWm) { [void][IO.Directory]::CreateDirectory($dir) }
    foreach ($dir in $wm,$legacyWm) {
        $tasks = @(
            [pscustomobject]@{ Name=$names[0]; Definition=(New-StartupDefinition $names[0] "$dir\bin\AutoHotkey64.exe" ('"'+$dir+'\niri-hotkeys.ahk"') $dir 1) }
            [pscustomobject]@{ Name=$names[1]; Definition=(New-StartupDefinition $names[1] $rust 'shell --autostart' $Shell 0) }
        )
        if ($dir -eq $legacyWm) {
            foreach ($task in $tasks) { $task.Definition.RegistrationInfo.Source = '' }
        }
        foreach ($v in '1.1.0','1.2.0','1.3.0','1.3.1','1.3.2','1.4.0','1.4.1','1.5.0','1.6.0') {
            if (!(Test-OwnedUpgrade $tasks $v $dir)) { throw "Valid installation rejected $v $dir" }
        }
        if (Test-OwnedUpgrade $tasks '1.6.1' $dir) { throw 'Downgrade accepted' }
        $tasks[0].Definition.Actions.Item(1).Path = "$testDir\unrelated.exe"
        if (Test-OwnedUpgrade $tasks '1.4.1' $dir) { throw 'Unrelated action accepted' }
    }
    $old = "$legacyWm\applications.json".Replace('\','\\')
    $text = '{"unknown":0,"on":false,"app_specific_configuration_path":"' + $old + '"}'
    [IO.File]::WriteAllText("$legacyWm\komorebi.json",$text)
    [IO.File]::WriteAllText("$legacyWm\applications.json",'[]')
    [IO.File]::WriteAllText("$legacyWm\niri-hotkeys.ahk",'; custom')
    Copy-PreviousSettings $legacyWm $wm
    $actual = [IO.File]::ReadAllText("$wm\komorebi.json")
    if ($actual -cne $text.Replace($old,"$wm\applications.json".Replace('\','\\'))) { throw 'Settings changed' }
    if ([IO.File]::ReadAllText("$wm\niri-hotkeys.ahk") -cne '; custom') { throw 'Lost custom hotkeys' }
    [IO.File]::WriteAllText("$Root\startup.ps1",'old')
    [IO.File]::WriteAllText($rust,'old')
    foreach ($dir in $wm,$legacyWm) {
        $migrating = $dir -eq $legacyWm
        $stamp = [guid]::NewGuid().ToString('N')
        $stopped = $false
        $restarted = $null
        $restored = 0
        Save-Installation $stamp $dir
        if (!$stopped -or (Test-Path $Shell)) { throw 'Save did not finish' }
        [void][IO.Directory]::CreateDirectory($Shell)
        [IO.File]::WriteAllText($rust,'failed update')
        Restore-Installation $stamp
        if ($restarted -ne $dir -or [IO.File]::ReadAllText($rust) -ne 'old' -or
            ($migrating -and $restored -ne 2) -or (Test-Path $transaction)) { throw 'Rollback failed' }
    }
    Write-Output 'OK: task validation, settings preservation, managed and legacy rollback'
} finally {
    $full = [IO.Path]::GetFullPath($testDir)
    if ([IO.Path]::GetDirectoryName($full) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and
        [IO.Path]::GetFileName($full) -match '^ponie-upgrade-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $full -Recurse -Force
    }
}
