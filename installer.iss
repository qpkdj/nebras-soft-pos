#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef MyAppExeName
  #define MyAppExeName "nebras_pos.exe"
#endif
#ifndef ReleaseDir
  #define ReleaseDir "build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{A7E4C91B-5F2D-4B8A-9C31-8E6F4D2A1B90}
AppName=Nebras SofT Pos
AppVersion={#MyAppVersion}
AppPublisher=Nebras SofT
DefaultDirName={localappdata}\Temp\NebrasSofT_Runtime
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
DisableFinishedPage=yes
Uninstallable=no
CreateUninstallRegKey=no
OutputDir=installer_output
OutputBaseFilename=NibrasSoft_Pos_v{#MyAppVersion}
SetupIconFile=windows\runner\resources\app_icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Attribs: hidden system

[Run]
Filename: "{app}\{#MyAppExeName}"; Flags: nowait skipifsilent
