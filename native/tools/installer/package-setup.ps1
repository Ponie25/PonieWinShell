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
$root = (Resolve-Path "$PSScriptRoot\..\..\..").Path
$version = (Get-Content "$root\native\Cargo.toml" | Select-String '^version = "(\d+\.\d+\.\d+)"$').Matches.Groups[1].Value
if (!$version) { throw 'Missing native version' }
$pkg = "PonieWinShell-$version-windows-x64"
$zip = "$assets\$pkg.zip"
$expected = (Get-Content -LiteralPath "$zip.sha256" -Raw).Trim()
if ($expected -notmatch '^[0-9a-f]{64}$' -or (Get-FileHash -LiteralPath $zip).Hash -ne $expected) {
    throw "Incorrect asset $pkg.zip"
}
[void][IO.Directory]::CreateDirectory($stage)
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip,$stage)
    if ((Get-Content -LiteralPath "$stage\$pkg\VERSION" -Raw).Trim() -ne $version) {
        throw 'Unexpected shell version'
    }
    # Package only the fork in this checkout, never a local target/ or an external ZIP.
    $src = "$root\komorebi"
    $files = @(git -C $root ls-files -- komorebi/ | Where-Object { $_ -notmatch '^komorebi/\.' })
    if ($LASTEXITCODE -or 'komorebi/Cargo.lock' -notin $files -or
        'komorebi/komorebic/applications.json' -notin $files -or
        'komorebi/komorebi/src/desktop_rules.rs' -notin $files) { throw 'Incomplete Komorebi checkout' }
    $archive = [IO.Compression.ZipFile]::Open("$stage\komorebi-source.zip",'Create')
    try {
        foreach ($path in $files) {
            $relative = $path.Substring('komorebi/'.Length)
            $entry = $archive.CreateEntry($relative)
            $entry.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $stream = $entry.Open()
            try {
                $data = [IO.File]::ReadAllBytes("$src\$relative")
                $stream.Write($data,0,$data.Length)
            } finally { $stream.Dispose() }
        }
    } finally { $archive.Dispose() }
    Copy-Item -LiteralPath "$src\LICENSE.md" -Destination $stage
    Copy-Item -LiteralPath "$stage\komorebi-source.zip" -Destination $assets -Force
    Get-FileHash -LiteralPath "$assets\komorebi-source.zip"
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
