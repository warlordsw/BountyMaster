; Bounty Master Live Sync Companion - Inno Setup 6 Installer Script
; Open-Source (MIT) — Built transparently in GitHub Actions

#ifndef AppVersion
  #define AppVersion "1.5.5"
#endif

[Setup]
AppId={{8E9B3C4A-5F2D-4C1B-9A7E-6D4F8E2A1B90}
AppName=Bounty Master Live Sync Companion
AppVersion={#AppVersion}
AppVerName=Bounty Master Live Sync Companion {#AppVersion}
AppPublisher=Bounty Master (Open Source)
AppPublisherURL=https://warlordsw.github.io/BountyMaster/
AppSupportURL=https://github.com/warlordsw/BountyMaster/issues
AppUpdatesURL=https://github.com/warlordsw/BountyMaster/releases
DefaultDirName={localappdata}\BountyMaster
DefaultGroupName=Bounty Master
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=BountyMaster-Setup
SetupIconFile=bountymaster.ico
UninstallDisplayIcon={app}\BountyMaster-Companion.exe
UninstallDisplayName=Bounty Master Live Sync Companion
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no
VersionInfoVersion={#AppVersion}.0
VersionInfoCompany=Bounty Master (Open Source)
VersionInfoDescription=Bounty Master Live Sync Companion Installer for WoW: Forever
VersionInfoProductName=Bounty Master Live Sync Companion
VersionInfoProductVersion={#AppVersion}.0
VersionInfoCopyright=MIT License - Open Source

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "Start automatically with Windows (minimized to system tray)"; GroupDescription: "Additional options:"

[InstallDelete]
Type: filesandordirs; Name: "{app}\_internal"

[Files]
Source: "..\dist\BountyMaster-Companion\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Bounty Master Live Sync"; Filename: "{app}\BountyMaster-Companion.exe"; WorkingDir: "{app}"; IconFilename: "{app}\BountyMaster-Companion.exe"
Name: "{autodesktop}\Bounty Master Live Sync"; Filename: "{app}\BountyMaster-Companion.exe"; WorkingDir: "{app}"; IconFilename: "{app}\BountyMaster-Companion.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "BountyMasterCompanion"; ValueData: """{app}\BountyMaster-Companion.exe"" --minimized"; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\BountyMaster-Companion.exe"; Description: "{cm:LaunchProgram,Bounty Master Live Sync Companion}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\BountyMaster-Companion.exe"; Flags: nowait skipifnotsilent
