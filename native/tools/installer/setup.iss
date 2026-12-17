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
WelcomeLabel2=For personal use on Windows 11 x64. Sign in as an administrator and accept UAC with the same account.%n%nSetup includes PonieShell and builds the custom Komorebi from source. It downloads AutoHotkey 2, a temporary Rust toolchain and dependencies. Allow several minutes, an Internet connection and 8 GB of temporary space.%n%nTwo high-priority logon tasks will start the shell normally and Komorebi with elevated hotkeys. Your rice profile is preserved.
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
begin
  Result := RunScript(Dir + '\startup.ps1', ExpandConstant('-Mode ' + Mode +
    ' -Root "{app}" -Shell "{#UserShell}"'));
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
    Result := 'A clean installation and the same administrator account are required. ' + Details;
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
  finally
    Busy.Hide;
  end;
end;

procedure RegisterStartup;
begin
#ifdef Smoke
  if not Startup(ExpandConstant('{app}'), 'Test') then
#else
  if not Startup(ExpandConstant('{app}'), 'Install') then
#endif
    RaiseException('Startup validation failed. ' + Details);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
#ifndef Smoke
  if CurUninstallStep = usUninstall then
    if not Startup(ExpandConstant('{app}'), 'Remove') then
      RaiseException('Could not remove startup. ' + Details);
#endif
end;
