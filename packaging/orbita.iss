#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#ifndef ReleaseDir
  #define ReleaseDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\dist"
#endif

[Setup]
AppId={{C1F7257B-4298-4E81-87E3-5636931FFC91}
AppName=Órbita
AppPublisher=Órbita
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\Orbita
DefaultGroupName=Órbita
UninstallDisplayIcon={app}\orbita.exe
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
DisableProgramGroupPage=yes
OutputDir={#OutDir}
OutputBaseFilename=Orbita-{#AppVersion}-Windows-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Tasks]
Name: "desktopicon"; Description: "Criar atalho na área de trabalho"; Flags: unchecked

[Icons]
Name: "{autoprograms}\Órbita"; Filename: "{app}\orbita.exe"
Name: "{autodesktop}\Órbita"; Filename: "{app}\orbita.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\orbita.exe"; Description: "Abrir a Órbita"; Flags: nowait postinstall skipifsilent
