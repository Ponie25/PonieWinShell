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
$pkg = 'PonieWinShell-1.1.0-windows-x64'
$inputs = @{
    "$pkg.zip" = 'F19345A33D1DA1CE4BCAFDE1581D5D0F7FD6250A0633F86E3D3CAA48C8DD7628'
    'komorebi-source.zip' = '4C287FEF8328858E3ACC81853C4FBCF883D7DC6A425C042C9785C65DEC0FA81A'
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
