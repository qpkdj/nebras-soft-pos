#ifndef AppExeName
  #define AppExeName "nebras_soft_pos.exe"
#endif

[Setup]
AppId={{8F3A2C1B-9D4E-4B5A-8C7E-1234567890AB}
AppName=Nebras SofT Pos
AppVersion=1.0.0
AppPublisher=Nebras SofT - م. أحمد البدوي
DefaultDirName={autopf}\Nebras SofT Pos
DefaultGroupName=Nebras SofT Pos
OutputDir=..\output
OutputBaseFilename=Nebras_SofT_Pos_Setup
#if FileExists("..\assets\app_icon.ico")
SetupIconFile=..\assets\app_icon.ico
#endif
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Nebras SofT Pos"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\Nebras SofT Pos"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,Nebras SofT Pos}"; Flags: nowait postinstall skipifsilent
