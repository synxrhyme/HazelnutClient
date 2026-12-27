; Gebaut mit build_installer.ps1, das Version und Ordner übergibt.
; Installiert nur für den angemeldeten Benutzer. Konto und Chats liegen getrennt unter %APPDATA%.
#ifndef AppVersion
  #error Bitte build_installer.ps1 benutzen
#endif
#ifndef TestVariant
  #define AppName "Hazelnut"
  #define Id "6E0B2C58-3B1C-4D57-9A53-0F7C2C1B7E41"
  #define DataName "hazelnut"
  #define KeyName "hazelnut_device_key"
  #define MutexName "Local\synxrhyme.Hazelnut"
#else
  #define AppName "Hazelnut Test"
  #define Id "B1A5D0E2-77C4-4E0B-8F0C-5D2B9E3A6C10"
  #define DataName "hazeltst"
  #define KeyName "hazeltst_device_key"
  #define MutexName "Local\synxrhyme.Hazeltst"
#endif

[Setup]
; Nie ändern: daran erkennt Setup eine vorhandene Installation
AppId={{{#Id}}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=synxrhyme
AppPublisherURL=https://hazelnut.synxrhyme.com
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\{#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\hazelnut.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#OutDir}
OutputBaseFilename={#OutName}
; Die App beendet sich über --quit. WM_CLOSE würde sie nur in den Infobereich schicken.
CloseApplications=no

[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
de.StillRunning=Hazelnut läuft noch. Bitte beende es über das Symbol im Infobereich und versuche es dann erneut.
en.StillRunning=Hazelnut is still running. Please quit it from the notification area icon and try again.
de.OtherInstaller=Hazelnut ist schon mit dem MSI-Paket installiert. Bitte deinstalliere es zuerst in den Windows-Einstellungen. Konto und Chats bleiben dabei erhalten.
en.OtherInstaller=Hazelnut is already installed from the MSI package. Please uninstall it first in Windows Settings. Your account and chats are kept.
de.Downgrade=Installiert ist die neuere Version %1. Version %2 kann mit deinen Daten Probleme machen.%n%nTrotzdem die ältere Version installieren?
en.Downgrade=The newer version %1 is installed. Version %2 may cause problems with your data.%n%nInstall the older version anyway?
de.DeleteData=Auch dein Konto und alle Chats auf diesem PC löschen?%n%nDas Konto ist dann für immer weg, denn der Schlüssel dafür liegt nur auf diesem PC. Mit „Nein“ bleiben die Daten für eine spätere Installation erhalten.
en.DeleteData=Also delete your account and all chats on this PC?%n%nThe account will be gone for good because its key only exists on this PC. Choose "No" to keep the data for a later installation.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Assets einer älteren Version nicht liegen lassen
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\hazelnut.exe"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\hazelnut.exe"; Tasks: desktopicon

[Registry]
; Woran sich EXE und ein späteres MSI erkennen: Es darf nur eines von beiden installiert sein
Root: HKCU; Subkey: "Software\synxrhyme\{#AppName}"; ValueType: string; ValueName: "Installer"; ValueData: "exe"; Flags: uninsdeletekey
; Den Autostart schaltet die App selbst. Ist er an, zeigt er nach der Installation auf diese Version.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#AppName}"; ValueData: "{app}\hazelnut.exe --hidden"; Check: HasAutostart

[Run]
Filename: "{app}\hazelnut.exe"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[Code]
const
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  ApprovedKey = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run';

function HasAutostart: Boolean;
begin
  Result := RegValueExists(HKCU, RunKey, '{#AppName}');
end;

{ False, wenn die App danach noch läuft }
function QuitApp: Boolean;
var
  Code: Integer;
begin
  if CheckForMutexes('{#MutexName}') and FileExists(ExpandConstant('{app}\hazelnut.exe')) then
    Exec(ExpandConstant('{app}\hazelnut.exe'), '--quit', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := not CheckForMutexes('{#MutexName}');
end;

function InitializeSetup: Boolean;
var
  Installed: String;
  Old, New: Int64;
begin
  Result := not (RegQueryStringValue(HKCU, 'Software\synxrhyme\{#AppName}', 'Installer', Installed) and (Installed = 'msi'));
  if not Result then
    SuppressibleMsgBox(CustomMessage('OtherInstaller'), mbError, MB_OK, IDOK)
  else if RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{{#Id}}_is1', 'DisplayVersion', Installed)
    and StrToVersion(Installed, Old) and StrToVersion('{#AppVersion}', New) and (ComparePackedVersion(Old, New) > 0) then
    Result := SuppressibleMsgBox(FmtMessage(CustomMessage('Downgrade'), [Installed, '{#AppVersion}']),
      mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  if not QuitApp then
    Result := CustomMessage('StillRunning');
end;

function InitializeUninstall: Boolean;
begin
  Result := QuitApp;
  if not Result then
    SuppressibleMsgBox(CustomMessage('StillRunning'), mbError, MB_OK, IDOK);
end;

procedure DeleteUserData;
var
  Code: Integer;
begin
  DelTree(ExpandConstant('{userappdata}\synxrhyme\{#DataName}'), True, True, True);
  RemoveDir(ExpandConstant('{userappdata}\synxrhyme'));
  { Geräteschlüssel: im TPM oder, ohne TPM, im Speicher von Windows }
  Exec(ExpandConstant('{sys}\certutil.exe'), '-user -csp "Microsoft Platform Crypto Provider" -delkey {#KeyName}', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\certutil.exe'), '-user -csp "Microsoft Software Key Storage Provider" -delkey {#KeyName}', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

var
  DeleteData: Boolean;

procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if Step = usUninstall then
    { Ohne Rückfrage (stille Deinstallation) bleiben die Daten }
    DeleteData := SuppressibleMsgBox(CustomMessage('DeleteData'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES;
  if Step <> usPostUninstall then
    Exit;
  RegDeleteValue(HKCU, RunKey, '{#AppName}');
  RegDeleteValue(HKCU, ApprovedKey, '{#AppName}');
  if DeleteData then
    DeleteUserData;
end;
