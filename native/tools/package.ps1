# Run from a VS x64 developer environment with the Qt MSVC runtime on PATH.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Destination,
    [Parameter(Mandatory)][string]$CrtDirectory,
    [string]$FFmpegArchive,
    [string[]]$DeltaBase
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot\..\..").Path
$dist=[IO.Path]::GetFullPath($Destination)
$crt=(Resolve-Path -LiteralPath $CrtDirectory).Path
if ((Test-Path -LiteralPath $dist) -or (Test-Path -LiteralPath "$dist.zip")) {
    throw "Use a fresh output directory."
}
if (!(Test-Path -LiteralPath "$crt\vcruntime140.dll")) {throw 'Supply x64 Microsoft.VC143.CRT.'}
$ffName='ffmpeg-9.0.2-essentials_build'
if (!$FFmpegArchive) {
    $FFmpegArchive=Join-Path ([IO.Path]::GetTempPath()) "$ffName.zip"
    if (!(Test-Path -LiteralPath $FFmpegArchive)) {
        & "$env:SystemRoot\System32\curl.exe" -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 --max-time 600 "https://github.com/GyanD/codexffmpeg/releases/download/9.0.2/$ffName.zip" -o $FFmpegArchive
        if ($LASTEXITCODE) {throw 'FFmpeg download failed'}
    }
}
$FFmpegArchive=(Resolve-Path -LiteralPath $FFmpegArchive).Path
if ((Get-FileHash -LiteralPath $FFmpegArchive).Hash -ne '60F467265B1E312373DBCD92200C2618A74850F98D3D078E94296BB3FA2047BA') {
    throw 'Unexpected FFmpeg archive. Check the 9.0.2 essentials ZIP.'
}
Push-Location $root
try {
    $target=(cargo metadata --locked --no-deps --format-version 1 | ConvertFrom-Json).target_directory
    if ($LASTEXITCODE) {throw 'Cargo metadata failed'}
    cargo build --locked --release --bin PonieShell --no-default-features
    if ($LASTEXITCODE) {throw 'Production build failed'}
    New-Item -ItemType Directory -Path $dist | Out-Null
    Copy-Item -LiteralPath "$target\release\PonieShell.exe" -Destination $dist
    Copy-Item -LiteralPath "$root\PonieBar\LICENSE-PonieShadowShell.txt" -Destination $dist
    Copy-Item -LiteralPath "$PSScriptRoot\licenses" -Destination "$dist\licenses" -Recurse
    New-Item -ItemType Directory -Path "$dist\ponieshell" | Out-Null
    Copy-Item -LiteralPath "$root\ponieshell\qml" -Destination "$dist\ponieshell" -Recurse
    $qtBin=if ($env:QMAKE) {Split-Path -Parent $env:QMAKE} else {Split-Path -Parent (Get-Command qmake.exe).Source}
    & "$qtBin\windeployqt.exe" --release --qmldir "$root\ponieshell\qml" --qml-deploy-dir "$dist\imports" --no-translations --no-opengl-sw --no-compiler-runtime --skip-plugin-types qmltooling --include-plugins qoffscreen,qjpeg,qsvg "$dist\PonieShell.exe"
    if ($LASTEXITCODE) {throw 'Qt deployment failed'}
    @('[Paths]','Prefix=.','Plugins=.','QmlImports=imports') | Set-Content -LiteralPath "$dist\qt.conf" -Encoding ascii
    Get-ChildItem -LiteralPath $crt -Filter '*.dll' -File | Copy-Item -Destination $dist
    foreach ($file in 'Qt6Core.dll','Qt6Quick.dll','platforms\qwindows.dll','ponieshell\qml\Shell.qml','ponieshell\qml\settings\Settings.qml','imports\QtQuick\qmldir','vcruntime140.dll') {
        if (!(Test-Path -LiteralPath "$dist\$file")) {throw "Missing $file"}
    }
    if (Get-ChildItem -LiteralPath $dist -Recurse -File | Where-Object Name -Match 'python|pyqt|\.py[wc]?$') {
        throw 'Unexpected Python files'
    }
    New-Item -ItemType Directory -Path "$dist\tools" | Out-Null
    $archive=[IO.Compression.ZipFile]::OpenRead($FFmpegArchive)
    try {
        foreach ($pair in @{'bin/ffmpeg.exe'='tools\ffmpeg.exe';'LICENSE'='licenses\FFmpeg-GPL.txt';'README.txt'='licenses\FFmpeg-build.txt'}.GetEnumerator()) {
            $entry=$archive.GetEntry("$ffName/$($pair.Key)")
            if (!$entry) {throw "Missing FFmpeg asset $($pair.Key)"}
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $dist $pair.Value))
        }
    } finally { $archive.Dispose() }
    if ((Get-FileHash "$dist\tools\ffmpeg.exe").Hash -ne '3256173F3F8BFFD7DF12227C68ADF68025EDB1832273A9530688A7BB1ED8EDEC') {
        throw 'Unexpected FFmpeg executable'
    }
    Copy-Item -LiteralPath "$PSScriptRoot\prepare-hotkeys.ps1" -Destination "$dist\tools"
    Copy-Item -LiteralPath "$PSScriptRoot\installer\niri-hotkeys.ahk" -Destination "$dist\tools"
    Copy-Item -LiteralPath "$PSScriptRoot\apply-update.ps1" -Destination "$dist\tools"
    $version=(cargo metadata --locked --no-deps --format-version 1 | ConvertFrom-Json).packages[0].version
    [IO.File]::WriteAllText("$dist\VERSION",$version)
    [IO.Compression.ZipFile]::CreateFromDirectory($dist,"$dist.zip",[IO.Compression.CompressionLevel]::Optimal,$true)
    [IO.File]::WriteAllText("$dist.zip.sha256",(Get-FileHash -LiteralPath "$dist.zip").Hash)
    if ($DeltaBase) {
        # Only omit files identical in every supplied extracted release.
        $folder="PonieWinShell-$version-windows-x64"
        if ([IO.Path]::GetFileName($dist) -ne $folder) { throw "Use $folder for delta builds" }
        $bases=foreach ($base in $DeltaBase) { (Resolve-Path -LiteralPath $base).Path }
        $delta=Join-Path (Split-Path -Parent $dist) "PonieWinShell-$version-delta-x64.zip"
        $zip=[IO.Compression.ZipFile]::Open($delta,[IO.Compression.ZipArchiveMode]::Create)
        try {
            $reuse=[Text.StringBuilder]::new()
            foreach ($file in [IO.Directory]::EnumerateFiles($dist,'*','AllDirectories')) {
                $rel=$file.Substring($dist.Length+1)
                $hash=(Get-FileHash -LiteralPath $file).Hash
                $same=$true
                foreach ($base in $bases) {
                    $old=Join-Path $base $rel
                    if (![IO.File]::Exists($old) -or (Get-FileHash -LiteralPath $old).Hash -ne $hash) {
                        $same=$false
                        break
                    }
                }
                if ($same) {
                    [void]$reuse.AppendLine("$hash  $rel")
                } else {
                    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$file,"$folder/"+$rel.Replace('\','/'))
                }
            }
            $writer=[IO.StreamWriter]::new($zip.CreateEntry("$folder/reuse.sha256").Open())
            try { $writer.Write($reuse.ToString()) } finally { $writer.Dispose() }
        } finally { $zip.Dispose() }
        Get-FileHash -LiteralPath $delta
    }
    Get-FileHash -LiteralPath "$dist\PonieShell.exe","$dist.zip" | Format-List
} finally {
    Pop-Location
}
