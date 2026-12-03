; Atlas for Windows installer: installs for the current user only (no admin prompt), about 1 MB.
[Setup]
AppId={{2310AC3F-250D-4255-B9C5-EF56A3DA3934}
AppName=Atlas
AppVersion=1.0
AppVerName=Atlas
AppPublisher=Ninebolt Studios
AppPublisherURL=https://atlas.browser-atlas.workers.dev
DefaultDirName={localappdata}\Programs\Atlas
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
OutputDir=dist
OutputBaseFilename=Atlas-Windows
SetupIconFile=atlas.ico
UninstallDisplayIcon={app}\Atlas.exe
UninstallDisplayName=Atlas
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
WizardSizePercent=100
CloseApplications=yes
MinVersion=10.0

[Tasks]
Name: "desktopicon"; Description: "Put Atlas on the desktop"

[Files]
Source: "bin\Release\net48\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion; Excludes: "selftest.log"

[Icons]
Name: "{autoprograms}\Atlas"; Filename: "{app}\Atlas.exe"
Name: "{autodesktop}\Atlas"; Filename: "{app}\Atlas.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Atlas.exe"; Description: "Open Atlas"; Flags: nowait postinstall skipifsilent
