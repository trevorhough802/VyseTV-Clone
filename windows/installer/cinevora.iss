; Inno Setup script for the Cinevora Windows installer.
; Built in CI by .github/workflows/release.yml:
;   iscc /DAppVersion=1.0.0 /DSourceDir=<release folder> /DOutputDir=<dir> cinevora.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\installer"
#endif

[Setup]
CloseApplications=force
RestartApplications=no
AppId={{6F4B2C1E-8A3D-4E7B-9C21-5D0E3A9B7F42}
AppName=Cinevora
AppVersion={#AppVersion}
AppPublisher=Cinevora
DefaultDirName={autopf}\Cinevora
DefaultGroupName=Cinevora
DisableProgramGroupPage=yes
OutputDir={#OutputDir}
OutputBaseFilename=Cinevora-Setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Per-user install by default so no admin prompt is needed.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
UninstallDisplayIcon={app}\cinevora.exe
SetupIconFile=..\runner\resources\app_icon.ico

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Cinevora"; Filename: "{app}\cinevora.exe"
Name: "{autodesktop}\Cinevora"; Filename: "{app}\cinevora.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\cinevora.exe"; Description: "Launch Cinevora"; Flags: nowait postinstall skipifsilent
; Auto-updates run this installer silently; relaunch the app afterwards.
Filename: "{app}\cinevora.exe"; Flags: nowait; Check: WizardSilent
