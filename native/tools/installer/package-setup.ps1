[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Assets,
    [string]$Compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    [switch]$Smoke
)
$ErrorActionPreference = 'Stop'
$assets = (Resolve-Path -LiteralPath $Assets).Path
$base = [IO.Path]::GetTempPath().TrimEnd('\')
$stage = Join-Path $base ("stage-" + [guid]::NewGuid().ToString('N'))
$pkg = 'PonieWinShell-1.2.0-windows-x64'
$inputs = @{
    "$pkg.zip" = 'AF29AF308D3F54C3BD69361A980B6B580F7DDA203DA939180E02168D718FC901'
    'komorebi-source.zip' = '243B672648F7A32E535CACB1B7CF3C2F878C452FDB3BA5B30E847A9B9EDAA468'
}
foreach ($file in $inputs.Keys) {
    if ((Get-FileHash -LiteralPath "$assets\$file").Hash -ne $inputs[$file]) { throw "Incorrect asset $file" }
}
[void][IO.Directory]::CreateDirectory($stage)
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory("$assets\$pkg.zip",$stage)
    Copy-Item "$assets\komorebi-source.zip" $stage
    & "$env:SystemRoot\System32\tar.exe" -xf "$stage\komorebi-source.zip" -C $stage LICENSE.md
    if ($LASTEXITCODE) { throw 'Komorebi license missing.' }
    $flags = @('/Q',"/DShellDir=$stage\$pkg","/DSourceRoot=$stage","/DOutput=$assets")
    $output = 'Setup.exe'
    if ($Smoke) {
        $test = Join-Path $env:TEMP ('pw-' + [IO.Path]::GetRandomFileName())
        Write-Host "Isolated test directory $test"
        $flags += @('/DSmoke',"/DTestRoot=$test")
        $output = 'Smoke.exe'
    }
    & $Compiler @flags "$PSScriptRoot\setup.iss"
    if ($LASTEXITCODE) { throw "ISCC failed ($LASTEXITCODE)" }
    Get-FileHash -LiteralPath "$assets\$output"
} finally {
    if ((Split-Path -Parent $stage) -eq $base -and (Split-Path -Leaf $stage) -match '^stage-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
