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
$pkg = 'PonieWinShell-1.4.0-windows-x64'
$inputs = @{
    "$pkg.zip" = 'CFA5A0FBB00F957071962A63C4F567C6BE672473DA004C21EF3D8D13CEEAC3E6'
    'komorebi-source.zip' = '2DE23748382F14AE278E342505CDDE963EE601B4A8F444279E41564C79BD7DF0'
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
