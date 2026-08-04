; Inno Setup script for PhotoPilot AI.
; Packages the built Flutter Release folder (which includes the bundled
; engine\ subfolder) into a single friendly installer: PhotoPilotAI-Setup.exe.
;
; Compiled automatically by the GitHub Actions Windows build. To compile
; manually: install Inno Setup 6, then run
;   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\photopilot.iss

#define MyAppName "PhotoPilot AI"
#define MyAppVersion "1.0.0"
#define MyAppExe "photopilot_ai.exe"
; Path to the Flutter release output (relative to the repo root).
#define ReleaseDir "..\app\build\windows\x64\runner\Release"

[Setup]
AppId={{A7E4C2F1-6B3D-4E8A-9C1F-2D5B8E0A3C77}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=PhotoPilot AI
DefaultDirName={autopf}\PhotoPilot AI
DefaultGroupName=PhotoPilot AI
DisableProgramGroupPage=yes
; Install per-user so no administrator rights / UAC prompt are needed.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\installer_output
OutputBaseFilename=PhotoPilotAI-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#MyAppExe}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\PhotoPilot AI"; Filename: "{app}\{#MyAppExe}"
Name: "{group}\Uninstall PhotoPilot AI"; Filename: "{uninstallexe}"
Name: "{userdesktop}\PhotoPilot AI"; Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Launch PhotoPilot AI now"; Flags: nowait postinstall skipifsilent
