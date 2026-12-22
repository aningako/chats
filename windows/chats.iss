; Inno Setup script for Chats (Windows). Per-user install, no admin needed.
; Created by aning with the help of Claude.
#define AppVer "1.4.10"
[Setup]
AppId={{6B1E2C4A-7D3F-4E8B-9A51-C4A7D2E9F013}
AppName=Chats
AppVersion={#AppVer}
AppPublisher=aning
AppPublisherURL=https://github.com/aningako/chats
AppComments=Lightweight dark-only app for Facebook Messenger chats. Created by aning with the help of Claude.
DefaultDirName={localappdata}\Programs\Chats
DefaultGroupName=Chats
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=dist
OutputBaseFilename=Chats-windows-setup-v{#AppVer}
SetupIconFile=chats.ico
UninstallDisplayIcon={app}\Chats.exe
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Shortcuts:"
Name: "startup"; Description: "Start Chats when Windows starts (in the tray)"; GroupDescription: "Startup:"; Flags: unchecked

[Files]
Source: "out\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\Chats"; Filename: "{app}\Chats.exe"
Name: "{autodesktop}\Chats"; Filename: "{app}\Chats.exe"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Chats"; ValueData: """{app}\Chats.exe"" --hidden"; Flags: uninsdeletevalue; Tasks: startup

[Run]
Filename: "{app}\Chats.exe"; Description: "Open Chats"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{cmd}"; Parameters: "/C taskkill /IM Chats.exe /F"; Flags: runhidden; RunOnceId: "KillChats"
