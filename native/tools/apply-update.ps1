# Run as the current user. Only the verified Setup executable requests UAC.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Digest,
    [Parameter(Mandatory)][ValidateRange(1,268435456)][long]$Size,
    [Parameter(Mandatory)][int]$Owner,
    [Parameter(Mandatory)][ValidateSet('shell','ui')][string]$Mode,
    [ValidatePattern('^[0-9a-fA-F]{64}$')][string]$DeltaDigest,
    [ValidateRange(1,268435456)][long]$DeltaSize,
    [switch]$Setup,
    [ValidatePattern('^[0-9a-f]{32}$')][string]$Handoff
)
$ErrorActionPreference='Stop'
$env:PSModulePath=Join-Path $PSHOME 'Modules'
$ProgressPreference='SilentlyContinue'
$root=Split-Path -Parent $PSScriptRoot
$parent=Split-Path -Parent $root
$stamp=[Guid]::NewGuid().ToString('N')
$work=Join-Path $parent ".PonieWinShell-$stamp"
$backup=Join-Path $parent "PonieWinShell-backup-$stamp"
$log=Join-Path $env:LOCALAPPDATA 'PonieShell\update.log'
$ready=$false
$moved=$false
$switched=$false
function Write-Step([string]$Text) {
    [IO.File]::AppendAllText($log,([DateTime]::UtcNow.ToString('s')+' '+$Text+[Environment]::NewLine))
    if (!$ready) { [Console]::WriteLine("STEP $Text") }
}
function Start-ShellVersion {
    $params=if($Mode -eq 'shell'){'shell'}else{'ui --page update'}
    Start-Process -FilePath (Join-Path $root 'PonieShell.exe') -WorkingDirectory $root -ArgumentList $params -PassThru
}
function Open-Package([string]$Asset,[long]$Bytes,[string]$Expected) {
    $url="https://github.com/Ponie25/PonieWinShell/releases/download/v$Version/$Asset"
    & "$env:SystemRoot\System32\curl.exe" --disable --fail --silent --location --proto '=https' --proto-redir '=https' --max-time 180 --max-filesize $Bytes --output $zip $url
    if ($LASTEXITCODE -ne 0) {throw 'Download failed'}
    Write-Step 'Verifying SHA-256'
    $file=[IO.File]::OpenRead($zip)
    try {
        if ($file.Length -ne $Bytes -or [BitConverter]::ToString($hash.ComputeHash($file)).Replace('-','') -ne $Expected) {
            throw 'Invalid package checksum'
        }
        $file.Position=0
        return $file
    } catch {
        $file.Dispose()
        throw
    }
}
function Expand-Package($Stream,[bool]$Delta) {
    $archive=[IO.Compression.ZipArchive]::new($Stream,[IO.Compression.ZipArchiveMode]::Read,$true)
    [long]$total=0
    try {
        foreach($entry in $archive.Entries){
            $name=$entry.FullName.Replace('/','\')
            $total+=$entry.Length
            if ($total -gt 1GB -or !$name.StartsWith("$folder\") -or $name.Contains(':') -or $name.Contains('..') -or
                ![IO.Path]::GetFullPath([IO.Path]::Combine($work,$name)).StartsWith("$stage\")) {throw 'Invalid archive entry'}
        }
        [IO.Compression.ZipFileExtensions]::ExtractToDirectory($archive,$work)
    } finally { $archive.Dispose() }
    if ($Delta) {
        # Reconstruct only listed files in a fresh directory. The live installation
        # stays untouched until all staged bytes have been verified.
        $manifest=Join-Path $stage 'reuse.sha256'
        # Close the manifest before copying. A mismatch must allow immediate cleanup.
        foreach ($line in [IO.File]::ReadAllLines($manifest)) {
            if ($line -notmatch '^([0-9A-F]{64})  (.+)$') { throw 'Invalid reuse manifest' }
            $expected=$Matches[1]
            $rel=$Matches[2]
            if ([IO.Path]::IsPathRooted($rel) -or $rel.Contains(':') -or $rel.Contains('..')) { throw 'Invalid reuse path' }
            $source=[IO.Path]::Combine($root,$rel)
            $target=[IO.Path]::Combine($stage,$rel)
            $total+=[IO.FileInfo]::new($source).Length
            if ($total -gt 1GB) { throw 'Oversized package' }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            $copy=[IO.File]::Open($target,[IO.FileMode]::CreateNew)
            try {
                $original=[IO.File]::OpenRead($source)
                try { $original.CopyTo($copy) } finally { $original.Dispose() }
                $copy.Position=0
                if ([BitConverter]::ToString($hash.ComputeHash($copy)).Replace('-','') -ne $expected) {
                    throw 'Local file mismatch'
                }
            } finally { $copy.Dispose() }
        }
        [IO.File]::Delete($manifest)
    }
    if ([IO.File]::ReadAllText("$stage\VERSION").Trim() -ne $Version) {throw 'Release version mismatch'}
    foreach($file in 'PonieShell.exe','Qt6Core.dll','platforms\qwindows.dll','ponieshell\qml\Shell.qml','ponieshell\qml\settings\UpdatePage.qml','tools\apply-update.ps1'){
        if (!(Test-Path -LiteralPath "$stage\$file" -PathType Leaf)){throw 'Incomplete Windows package'}
    }
}
try {
    $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $log))
    $old=Get-Process -Id $Owner
    if ($old.Path -ne (Join-Path $root 'PonieShell.exe')) {throw 'Wrong shell owner'}
    $installed=[version]([IO.File]::ReadAllText("$root\VERSION").Trim())
    if ($Setup) {
        $core="$env:ProgramFiles\PonieWinShell"
        $entry=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{9E422ED8-F654-498C-8301-229059605507}_is1' -ErrorAction SilentlyContinue
        if ($root -ne "$env:LOCALAPPDATA\Programs\PonieWinShell") {throw 'Unexpected shell path'}
        if (!$entry -and !(Test-Path -LiteralPath $core) -and [version]$Version -ge [version]'1.5.0') {
            # An old ZIP helper can already have installed this shell version.
            # Elevated Setup independently verifies both original tasks and paths.
            $legacy="$env:ProgramFiles\PonieShell\r3-horizontal-v2\Komorebi"
            foreach ($file in 'bin\ponie\komorebi.exe','bin\AutoHotkey64.exe','bin\komorebic.exe','niri-hotkeys.ahk','komorebi.json','applications.json') {
                if (!(Test-Path -LiteralPath "$legacy\$file" -PathType Leaf)) {throw 'Incomplete legacy installation'}
            }
            $machine=[version]'0.0.0'
        } else {
            if (!$entry -or $entry.InstallLocation.TrimEnd('\') -ne $core -or
                (Get-Content -LiteralPath "$core\owner.sid" -Raw).Trim() -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
                throw 'Update from the Windows account that installed PonieWinShell.'
            }
            $machine=[version]$entry.DisplayVersion
        }
        if ([version]$Version -lt $installed -or [version]$Version -lt $machine -or
            ([version]$Version -eq $installed -and $installed -eq $machine)) {
            throw 'Expected a newer Setup release'
        }
        if ($Handoff) {
            # Old helpers log the successful swap after five seconds. A UI-only
            # launch can reach this point before the original helper finishes.
            $expected=" Installed $Version. Previous version saved in $parent\PonieWinShell-backup-$Handoff"
            if ($installed -ne [version]$Version) {throw 'Release changed. Check for updates again.'}
            for ($i=0; $i -lt 40; $i++) {
                $line=Get-Content -LiteralPath $log -Encoding UTF8 -Tail 1
                if ($line -and $line.EndsWith($expected,[StringComparison]::OrdinalIgnoreCase)) {break}
                if (!$line -or !$line.EndsWith(' Restarting PonieShell')) {break}
                Start-Sleep -Milliseconds 250
            }
            if (!$line -or !$line.EndsWith($expected,[StringComparison]::OrdinalIgnoreCase) -or
                (Get-Item -LiteralPath $log).LastWriteTimeUtc -lt [DateTime]::UtcNow.AddMinutes(-2)) {
                throw 'Could not confirm the previous update. Click Try again to update Setup.'
            }
        }
    } elseif ([version]$Version -le $installed) {throw 'Expected a newer release'}
    $null=New-Item -ItemType Directory -Path $work
    $zip=Join-Path $work 'release.zip'
    $folder="PonieWinShell-$Version-windows-x64"
    $stage=Join-Path $work $folder
    $asset="$folder.zip"
    if ($Setup) {
        $asset='Setup.exe'
        $zip=Join-Path $work $asset
        Write-Step 'Downloading Setup.exe for PonieShell, Komorebi and AutoHotkey'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Add-Type -AssemblyName System.IO.Compression
    $hash=[Security.Cryptography.SHA256]::Create()
    try {
        $complete=$false
        if (!$Setup -and $DeltaDigest -and $DeltaSize -gt 0 -and $DeltaSize -lt $Size) {
            try {
                Write-Step 'Downloading changed files'
                $patch=Open-Package "PonieWinShell-$Version-delta-x64.zip" $DeltaSize $DeltaDigest
                try {
                    Write-Step 'Verifying local files'
                    Expand-Package $patch $true
                    $complete=$true
                } finally { $patch.Dispose() }
            } catch {
                Write-Step "Using full package: $($_.Exception.Message)"
                if ([IO.Directory]::Exists($stage)) {
                    if ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($stage)) -ne $work) { throw 'Invalid staging path' }
                    [IO.Directory]::Delete($stage,$true)
                }
            }
        }
        if (!$complete) {
            if (!$Setup) { Write-Step 'Downloading Windows x64' }
            $stream=Open-Package $asset $Size $Digest
        }
        if ($Setup) {
            # File.OpenRead denies writes and deletion through launch. Keep
            # PonieShell running until Setup finishes its preflight and build.
            if ($old.HasExited) {throw 'PonieShell closed before Setup started.'}
            Write-Step 'Approve UAC to update PonieShell, Komorebi and AutoHotkey'
            try {
                $installer=Start-Process -Verb RunAs -FilePath $zip -WorkingDirectory $work -ArgumentList '/SP- /SILENT /SUPPRESSMSGBOXES /NORESTART /PONIEUPDATE=1' -WindowStyle Hidden -PassThru
            } catch {
                if ($_.Exception.NativeErrorCode -eq 1223 -or $_.Exception.InnerException.NativeErrorCode -eq 1223) {
                    throw 'UAC cancelled. Click Try again when ready.'
                }
                throw
            }
            Write-Step 'Installing the full update. Building Komorebi can take several minutes.'
            $installer.WaitForExit()
            if ($installer.ExitCode -ne 0) {
                throw "Setup failed ($($installer.ExitCode)). See $env:LOCALAPPDATA\PonieWinShell-setup.log"
            }
            [IO.File]::AppendAllText($log,"Installed Setup $Version"+[Environment]::NewLine)
            # Setup alone stops and restarts the stack. Never run the ZIP swap.
            exit 0
        }
        if (!$complete) {
            Write-Step 'Checking and extracting files'
            Expand-Package $stream $false
        }
    } finally {
        $hash.Dispose()
        if ($stream) { $stream.Dispose() }
    }
    Write-Step 'Restarting PonieShell'
    [Console]::WriteLine('READY')
    [Console]::Out.Flush()
    $ready=$true
    if (!$old.WaitForExit(30000)) {throw 'Shell did not exit'}
    [IO.Directory]::Move($root,$backup)
    $moved=$true
    [IO.Directory]::Move($stage,$root)
    $switched=$true
    $new=Start-ShellVersion
    if ($new.WaitForExit(5000)) {throw 'New shell exited early'}
    Write-Step "Installed $Version. Previous version saved in $backup"
    if ($Mode -eq 'shell'){
        Start-Process -FilePath "$root\PonieShell.exe" -ArgumentList 'ui --page update' -WorkingDirectory $root
    }
} catch {
    $failure=$_.Exception.Message
    if (!$ready) { [Console]::WriteLine("ERROR $failure") }
    if ($ready -and $old.HasExited -and (!$new -or $new.HasExited)) {
        if ($switched) { [IO.Directory]::Move($root,(Join-Path $work 'failed')) }
        if ($moved) { [IO.Directory]::Move($backup,$root) }
        $null=Start-ShellVersion
    }
    if (Test-Path -LiteralPath (Split-Path -Parent $log)) { [IO.File]::AppendAllText($log,"Failed: $failure"+[Environment]::NewLine) }
    exit 1
} finally {
    if ($zip -and (Test-Path -LiteralPath $zip -PathType Leaf)){Remove-Item -LiteralPath $zip -Force}
    if ((Test-Path -LiteralPath $work) -and !(Get-ChildItem -LiteralPath $work -Force)){[IO.Directory]::Delete($work)}
}
