param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = 'Stop'
$work = $PSScriptRoot
$log = Join-Path $env:LOCALAPPDATA 'PonieWinShell-setup.log'
$system = [Environment]::SystemDirectory
$tar = "$system\tar.exe"
$env:Path = "$system;$env:SystemRoot"
$env:PSModulePath = "$PSHOME\Modules"
$src = "$work\src"
$bin = "$work\payload\bin"
$rust = "$work\rust"
$gnu = "$rust\lib\rustlib\x86_64-pc-windows-gnu\bin\self-contained"
function Report([string]$line) {
    Write-Host $line
    Add-Content -LiteralPath $log -Value $line
}
function Unpack([string]$archive,[string]$folder,[string[]]$options) {
    & $tar -xf $archive -C $folder @options
    if ($LASTEXITCODE) { throw "Cannot extract $archive" }
}
try {
    Set-Location -LiteralPath $work
    Set-Content -LiteralPath $log -Value (Get-Date)
    # Cargo reads parent configs even with CARGO_HOME set. Never inherit a
    # developer's linker, wrapper or dependency override during installation.
    for ($dir = [IO.DirectoryInfo]$work; $dir; $dir = $dir.Parent) {
        foreach ($file in '.cargo\config','.cargo\config.toml') {
            if (Test-Path -LiteralPath (Join-Path $dir.FullName $file)) {
                throw "Unexpected Cargo configuration under $($dir.FullName). Use a separate temporary directory."
            }
        }
    }
    # Use only the pinned tools, separate Cargo home and the bundled lockfile.
    Get-ChildItem Env: | Where-Object Name -Match '^(CARGO|RUST|GIT_|CC$|CXX$|LIB$|INCLUDE$|AR$|TAR_|GCC_|COMPILER_PATH$|LIBRARY_PATH$)' |
        ForEach-Object { [Environment]::SetEnvironmentVariable($_.Name,$null,'Process') }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $env:GIT_CONFIG_GLOBAL = 'NUL'
    $env:CARGO_HOME = "$work\c"
    $env:CARGO_TARGET_DIR = "$work\t"
    $env:CARGO_BUILD_JOBS = [Math]::Min(8,[Environment]::ProcessorCount)
    $env:CARGO_NET_RETRY = '5'
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER = "$gnu\x86_64-w64-mingw32-gcc.exe"
    foreach ($folder in $src,$bin,$rust,"$bin\ponie","$work\temp") {
        [void][IO.Directory]::CreateDirectory($folder)
    }
    $env:TEMP = $env:TMP = "$work\temp"
    Unpack "$work\komorebi-source.zip" $src
    foreach ($row in Get-Content -LiteralPath "$work\downloads.txt") {
        $name,$url,$hash = $row.Split(' ')
        $file = Join-Path $work ([IO.Path]::GetFileName($url))
        Report "Downloading and verifying $name ($url)"
        if (!(Test-Path -LiteralPath $file)) {
            $download = @('-fsSL','--proto','=https','--proto-redir','=https','--connect-timeout','15',
                '--speed-limit','1024','--speed-time','30','--max-time','1200',$url,'-o',$file)
            & "$system\curl.exe" -q -4 @download
            if ($LASTEXITCODE) {
                Report "Retrying $name using the system network preference"
                & "$system\curl.exe" -q --retry 3 @download
            }
            if ($LASTEXITCODE) { throw "Download failed ($LASTEXITCODE) $url" }
        }
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $hash) {
            Remove-Item -LiteralPath $file -Force
            throw "Invalid SHA-256 for $file"
        }
        if ($name -eq 'ahk') {
            Unpack $file $bin @('AutoHotkey64.exe','license.txt')
        } elseif ($name -eq 'msys') {
            if ($url.Contains('-binutils-')) {
                Unpack $file $work @('ucrt64/bin/as.exe','ucrt64/bin/dlltool.exe')
                Copy-Item "$work\ucrt64\bin\as.exe" "$work\ucrt64\bin\x86_64-w64-mingw32-as.exe" -Force
            } else {
                Unpack $file $work @('ucrt64/bin/*.dll')
            }
        } else {
            Unpack $file $rust @('--strip-components','2')
        }
    }
    $env:Path = "$rust\bin;$work\ucrt64\bin;$gnu;$env:Path"
    Set-Location -LiteralPath $src
    Report 'Building Komorebi and its two clients. This can take several minutes.'
    $build = Start-Process "$rust\bin\cargo.exe" -ArgumentList 'build --locked --release -p komorebi -p komorebic -p komorebic-no-console' -WorkingDirectory $src -WindowStyle Hidden -RedirectStandardError "$work\cargo.log" -PassThru -Wait
    Get-Content "$work\cargo.log" | Add-Content -LiteralPath $log
    if ($build.ExitCode) { throw "Cargo failed ($($build.ExitCode))" }
    $env:Path = "$system;$env:SystemRoot"
    foreach ($exe in 'komorebi','komorebic','komorebic-no-console') {
        Copy-Item "$work\t\release\$exe.exe" $bin -Force
    }
    Copy-Item "$bin\komorebi.exe" "$bin\ponie" -Force
    Copy-Item "$src\komorebic\applications.json","$src\applications-LICENSE.txt","$src\LICENSE.md" "$work\payload" -Force
    Set-Location "$work\payload"
    foreach ($exe in 'komorebi','komorebic') {
        & "$bin\$exe.exe" --version
        if ($LASTEXITCODE) { throw "$exe startup test failed ($LASTEXITCODE)" }
    }
    $config = Get-Content "$work\komorebi.json" -Raw | ConvertFrom-Json
    $config.app_specific_configuration_path = "$Destination\applications.json"
    [IO.File]::WriteAllText("$work\payload\komorebi.json",($config | ConvertTo-Json -Depth 32))
    Copy-Item "$work\niri-hotkeys.ahk" "$work\payload" -Force
    $proc = Start-Process "$bin\AutoHotkey64.exe" -ArgumentList '/ErrorStdOut /Validate niri-hotkeys.ahk' -WorkingDirectory "$work\payload" -Wait -PassThru -WindowStyle Hidden
    if ($proc.ExitCode) { throw 'AHK validation failed' }
    Report 'Komorebi and AutoHotkey are ready.'
} catch {
    Report $_.Exception.Message
    Write-Host $_.ScriptStackTrace
    exit 1
}
