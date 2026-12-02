#ifndef MyAppVersion
  #define MyAppVersion "1.2.0"
#endif
#ifndef MyAppExeName
  #define MyAppExeName "nebras_soft_pos.exe"
#endif
#ifndef ReleaseDir
  #define ReleaseDir "build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{A7E4C91B-5F2D-4B8A-9C31-8E6F4D2A1B90}
AppName=Nebras SofT Pos
AppVersion={#MyAppVersion}
AppPublisher=Nebras SofT
DefaultDirName={autopf}\NebrasSofT_Pos
DisableProgramGroupPage=yes
OutputDir=installer_output
OutputBaseFilename=NebrasSoft_Setup_v{#MyAppVersion}
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional icons:"

[Files]
Source: "{#ReleaseDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ReleaseDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion; Attribs: hidden system
Source: "{#ReleaseDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs; Attribs: hidden system

[Icons]
Name: "{autoprograms}\Nebras SofT Pos"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\Nebras SofT Pos"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch Nebras SofT Pos"; Flags: nowait postinstall skipifsilent
