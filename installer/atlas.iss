; ATLAS Next-Generation File Manager — Inno Setup 6 Installer Script
; Builds: dist\ATLAS-<Version>-windows-x64-setup.exe
;
; Shared Cyberpunk A+V icon across:
;   - Setup executable (SetupIconFile)
;   - Desktop shortcut
;   - Start Menu shortcut
;   - Control Panel / Apps & Features entry (UninstallDisplayIcon)
;   - Uninstaller executable

#ifndef MyAppVersion
  #define MyAppVersion "1.1.0"
#endif
#ifndef MyAppPublisher
  #define MyAppPublisher "indoctrinatedrecluse"
#endif
#ifndef MyAppURL
  #define MyAppURL "https://github.com/indoctrinatedrecluse/Atlas"
#endif
#ifndef SourceDistDir
  #define SourceDistDir "..\dist"
#endif

[Setup]
AppId={{8F6C2B4D-9A1E-4C7B-B3D2-5E1F8A7C9D01}
AppName=ATLAS File Manager
AppVersion={#MyAppVersion}
AppVerName=ATLAS File Manager {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\ATLAS
DefaultGroupName=ATLAS File Manager
DisableDirPage=no
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
OutputDir={#SourceDistDir}
OutputBaseFilename=ATLAS-{#MyAppVersion}-windows-x64-setup
SetupIconFile=..\assets\atlas.ico
UninstallDisplayIcon={app}\atlas.exe
UninstallDisplayName=ATLAS File Manager
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes
RestartApplications=yes
ChangesEnvironment=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked
Name: "startmenuicon"; Description: "Create a &Start Menu shortcut"; GroupDescription: "Additional shortcuts:"
Name: "contextmenu"; Description: "Add ""Open in ATLAS"" to Windows Explorer right-click menu"; GroupDescription: "Windows integration:"; Flags: unchecked

[Files]
Source: "{#SourceDistDir}\atlas.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDistDir}\atlas_native.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDistDir}\assets\cyber_bg.jpg"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "{#SourceDistDir}\assets\atlas_icon.png"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "{#SourceDistDir}\assets\atlas.ico"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "{#SourceDistDir}\assets\atlas_cursor.cur"; DestDir: "{app}\assets"; Flags: ignoreversion
Source: "{#SourceDistDir}\plugins\manifests\*"; DestDir: "{app}\plugins\manifests"; Flags: ignoreversion skipifsourcedoesntexist
Source: "{#SourceDistDir}\RELEASE.txt"; DestDir: "{app}"; Flags: ignoreversion isreadme skipifsourcedoesntexist

[Icons]
Name: "{autoprograms}\ATLAS File Manager"; Filename: "{app}\atlas.exe"; IconFilename: "{app}\assets\atlas.ico"; Tasks: startmenuicon
Name: "{autoprograms}\ATLAS (Native Windows)"; Filename: "{app}\atlas_native.exe"; IconFilename: "{app}\assets\atlas.ico"; Tasks: startmenuicon
Name: "{autodesktop}\ATLAS File Manager"; Filename: "{app}\atlas.exe"; IconFilename: "{app}\assets\atlas.ico"; Tasks: desktopicon

[Registry]
; Persist exact install directory so ATLAS's built-in auto-updater always upgrades in place.
Root: HKA; Subkey: "Software\ATLAS"; ValueType: string; ValueName: "InstallDir"; ValueData: "{app}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\ATLAS"; ValueType: string; ValueName: "Version"; ValueData: "{#MyAppVersion}"; Flags: uninsdeletevalue
Root: HKA; Subkey: "Software\ATLAS"; ValueType: string; ValueName: "InstallMode"; ValueData: "setup"; Flags: uninsdeletevalue
; Optional Windows Explorer "Open in ATLAS" context menu (shares the app icon)
Root: HKA; Subkey: "Software\Classes\Directory\shell\ATLAS"; ValueType: string; ValueData: "Open in ATLAS"; Tasks: contextmenu; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Directory\shell\ATLAS"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\assets\atlas.ico"; Tasks: contextmenu
Root: HKA; Subkey: "Software\Classes\Directory\shell\ATLAS\command"; ValueType: string; ValueData: """{app}\atlas.exe"" ""%1"""; Tasks: contextmenu
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\ATLAS"; ValueType: string; ValueData: "Open in ATLAS"; Tasks: contextmenu; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\ATLAS"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\assets\atlas.ico"; Tasks: contextmenu
Root: HKA; Subkey: "Software\Classes\Directory\Background\shell\ATLAS\command"; ValueType: string; ValueData: """{app}\atlas.exe"" ""%V"""; Tasks: contextmenu

[Run]
Filename: "{app}\atlas.exe"; Description: "Launch ATLAS File Manager"; Flags: nowait postinstall skipifsilent
Filename: "{app}\atlas.exe"; Flags: nowait skipifnotsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\.atlas"
