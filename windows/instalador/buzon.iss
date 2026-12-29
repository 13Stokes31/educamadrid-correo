; Instalador de Buzón (Inno Setup). Se instala solo para quien lo abre: no pide administrador.
; `Version` lo pone preparar.ps1. No cambies AppId: es lo que reconoce una versión anterior.
[Setup]
AppId={{6F0B1C52-3D0E-4B0B-9A57-9B1E0C7B2A41}
AppName=Buzón
AppVersion={#Version}
AppVerName=Buzón {#Version}
AppPublisher=Buzón
DefaultDirName={localappdata}\Programs\Buzon
DefaultGroupName=Buzón
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\entrega
OutputBaseFilename=buzon-{#Version}-windows-instalador
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\buzon.exe
UninstallDisplayName=Buzón
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "escritorio"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; Lo de la versión anterior, por si algún archivo ya no existe en esta.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\..\build\buzon\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Buzón"; Filename: "{app}\buzon.exe"
Name: "{autodesktop}\Buzón"; Filename: "{app}\buzon.exe"; Tasks: escritorio

[Registry]
; Lo que Buzón apunta para poder avisar: windows/runner/notices.cpp.
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\org.proyectocorreo.buzon"; Flags: dontcreatekey uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\CLSID\{{8B8BB53C-581F-4E97-A316-6748360C5DAB}"; Flags: dontcreatekey uninsdeletekey
; Abrirse al iniciar sesión, si se elige en Ajustes: windows/runner/login.cpp.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "org.proyectocorreo.buzon"; Flags: dontcreatekey uninsdeletevalue

[Run]
Filename: "{app}\buzon.exe"; Description: "{cm:LaunchProgram,Buzón}"; Flags: nowait postinstall skipifsilent

[Code]
// Abierto, aunque sea junto al reloj, no se podría borrar.
function InitializeUninstall(): Boolean;
begin
  Result := True;
  while Result and CheckForMutexes('org.proyectocorreo.buzon') do
    Result := SuppressibleMsgBox('Buzón sigue abierto. Si no ves su ventana, elige «Salir» en el sobre que hay junto al reloj. Después pulsa Aceptar.', mbError, MB_OKCANCEL, IDCANCEL) = IDOK;
end;
