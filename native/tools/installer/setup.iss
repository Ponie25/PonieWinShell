#define Version Trim(FileRead(FileOpen(ShellDir + "\VERSION")))
#ifdef Smoke
  #define UserShell TestRoot + "\Shell"
#else
  #define UserShell "{localappdata}\Programs\PonieWinShell"
#endif

[Setup]
AppName=PonieWinShell
AppVersion={#Version}
AppPublisher=Ponie25
AppPublisherURL=https://github.com/Ponie25/PonieWinShell
AppUpdatesURL=https://github.com/Ponie25/PonieWinShell/releases
#ifdef Smoke
AppId=PonieWinShellIsolatedSmoke
PrivilegesRequired=lowest
DefaultDirName={#TestRoot}\Core
CreateUninstallRegKey=no
OutputBaseFilename=Smoke
#else
AppId={{9E422ED8-F654-498C-8301-229059605507}
PrivilegesRequired=admin
DefaultDirName={autopf}\PonieWinShell
OutputBaseFilename=Setup
#endif
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0.22000
DisableDirPage=yes
UsePreviousAppDir=no
DisableProgramGroupPage=yes
DisableWelcomePage=no
CloseApplications=no
RestartApplications=no
WizardStyle=modern
SetupLogging=yes
Compression=lzma2/fast
SolidCompression=yes
DiskSpanning=no
LicenseFile={#SourceRoot}\LICENSE.md
UninstallDisplayName=PonieWinShell (Shell, Komorebi and AutoHotkey)
UninstallDisplayIcon={#UserShell}\PonieShell.exe
OutputDir={#Output}

[Messages]
WelcomeLabel1=Install PonieWinShell {#Version}
WelcomeLabel2=Windows 11 x64. Use your original administrator account for UAC. Setup includes FFmpeg. Recording requires NVIDIA NVENC.%n%nAllow several minutes, Internet and 8 GB free to download AutoHotkey and build Komorebi locally.%n%nUpgrading from Setup? Finish recording and save your work. Setup restarts PonieShell, Komorebi and hotkeys, backs up their old files and keeps your layout and rice profile. Custom hotkeys are preserved. The original r3 installation is retained after migration.
FinishedLabel=PonieWinShell is installed. Open PonieWinShell Settings from Start. Use Win + Left or Right for columns and Win + Up or Down for workspaces.

[Files]
Source: "startup.ps1"; Flags: dontcopy
Source: "build-wm.ps1"; Flags: dontcopy
Source: "downloads.txt"; Flags: dontcopy
Source: "komorebi.json"; Flags: dontcopy
Source: "niri-hotkeys.ahk"; Flags: dontcopy
Source: "{#SourceRoot}\komorebi-source.zip"; Flags: dontcopy
Source: "{#ShellDir}\*"; DestDir: "{#UserShell}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{tmp}\payload\*"; DestDir: "{app}\Komorebi"; Flags: external ignoreversion recursesubdirs createallsubdirs
Source: "startup.ps1"; DestDir: "{app}"; Flags: ignoreversion; AfterInstall: RegisterStartup

#ifndef Smoke
[Icons]
Name: "{userprograms}\PonieWinShell Settings"; Filename: "{#UserShell}\PonieShell.exe"; Parameters: "ui"; WorkingDir: "{#UserShell}"
Name: "{userprograms}\PonieWinShell"; Filename: "{#UserShell}\PonieShell.exe"; Parameters: "shell"; WorkingDir: "{#UserShell}"
#endif

[Code]
var
  Ready: Boolean;
  Completed: Boolean;
  Busy: TOutputMarqueeProgressWizardPage;

function RunScript(Script, Args: String): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{sysnative}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + Script + '" ' + Args,
    ExtractFileDir(Script), SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
  Log(Format('Script %s returned %d', [Script, Code]));
end;

function Startup(Dir, Mode: String): Boolean;
var
  Args: String;
begin
  Args := ExpandConstant('-Mode ' + Mode + ' -Root "{app}" -Shell "{#UserShell}"');
  if ExpandConstant('{param:PONIEUPDATE|0}') = '1' then
    Args := Args + ' -RequireUpgrade';
  Result := RunScript(Dir + '\startup.ps1', Args);
end;

function Details: String;
begin
  Result := ExpandConstant('See {localappdata}\PonieWinShell-setup.log for details.');
end;

procedure InitializeWizard;
begin
  Busy := CreateOutputMarqueeProgressPage('Preparing PonieWinShell', 'Building the custom window manager');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if Ready then exit;
  ExtractTemporaryFile('startup.ps1');
#ifndef Smoke
  if not Startup(ExpandConstant('{tmp}'), 'Check') then begin
    Result := 'Use the original administrator account for Setup or the r3 installation. Check for conflicting installations or active recordings. ' + Details;
    exit;
  end;
#endif
  Busy.SetText('Downloading tools, verifying SHA-256 and building Komorebi. Please wait several minutes.',
    ExpandConstant('Build log: {tmp}\cargo.log'));
  Busy.Show;
  try
    Busy.Animate;
    ExtractTemporaryFile('build-wm.ps1');
    ExtractTemporaryFile('downloads.txt');
    ExtractTemporaryFile('komorebi.json');
    ExtractTemporaryFile('niri-hotkeys.ahk');
    ExtractTemporaryFile('komorebi-source.zip');
    Ready := RunScript(ExpandConstant('{tmp}\build-wm.ps1'), ExpandConstant('-Destination "{app}\Komorebi"'));
    if not Ready then Result := 'The local build failed. ' + Details;
#ifndef Smoke
    if Ready then begin
      Ready := Startup(ExpandConstant('{tmp}'), 'Prepare');
      if not Ready then begin
        Startup(ExpandConstant('{tmp}'), 'Restore');
        Result := 'Could not prepare the upgrade. ' + Details;
      end;
    end;
#endif
  finally
    Busy.Hide;
  end;
end;

procedure RegisterStartup;
begin
#ifdef Smoke
  if not Startup(ExpandConstant('{app}'), 'Test') then
#else
  if not Startup(ExpandConstant('{tmp}'), 'Install') then
#endif
    RaiseException('Startup validation failed. ' + Details);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssDone then Completed := True;
end;

procedure DeinitializeSetup;
begin
#ifndef Smoke
  if not Completed and FileExists(ExpandConstant('{tmp}\upgrade.id')) then
    if not Startup(ExpandConstant('{tmp}'), 'Restore') then
      MsgBox('Automatic restore failed. Keep the backups. ' + Details, mbError, MB_OK);
#endif
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
#ifndef Smoke
  if CurUninstallStep = usUninstall then
    if not Startup(ExpandConstant('{app}'), 'Remove') then
      RaiseException('Could not remove startup. ' + Details);
#endif
end;
