#ifndef AppExeName
  #define AppExeName "nebras_soft_pos.exe"
#endif

[Setup]
AppId={{8F4C2A1E-9B73-4D62-A1E5-7C8F90D3E2B1}
AppName=Nebras SofT Pos
AppVersion=1.0.0
AppPublisher=Nebras SofT
DefaultDirName={autopf}\Nebras SofT Pos
DefaultGroupName=Nebras SofT Pos
AllowNoIcons=yes
OutputDir=..\output
OutputBaseFilename=Nebras_SofT_Pos_Setup
SetupIconFile=..\assets\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
PrivilegesRequired=admin

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Nebras SofT Pos"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"
Name: "{autodesktop}\Nebras SofT Pos"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,Nebras SofT Pos}"; Flags: nowait postinstall skipifsilent
