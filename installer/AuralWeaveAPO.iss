; AuralWeaveAPO Windows x64 Installer (Inno Setup 6.7+)
; App-only installation. Does NOT install or associate signed APO drivers.
#define MyAppName "AuralWeaveAPO"
#define MyAppVersion "0.2.0"
#define MyPublisher "AuralWeave"
#define MyAppExe "AuralWeaveAPO.exe"
#define MyAppID "{{8E326F2A-7C10-45D8-9043-E6E203965691}"
#define Repo ".."

[Setup]
AppId={#MyAppID}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyPublisher}
AppPublisherURL=https://github.com/funggier/AuralWeaveAPO
AppSupportURL=https://github.com/funggier/AuralWeaveAPO/issues
AppUpdatesURL=https://github.com/funggier/AuralWeaveAPO/releases
AppCopyright=Copyright (c) AuralWeave contributors
DefaultDirName={autopf}\AuralWeaveAPO\Settings
DefaultGroupName=AuralWeaveAPO
DisableProgramGroupPage=no
DisableDirPage=no
UsePreviousAppDir=yes
UsePreviousGroup=yes
Uninstallable=yes
UninstallDisplayName=AuralWeaveAPO
UninstallDisplayIcon={app}\{#MyAppExe}
AppModifyPath="{app}\Maintenance\AuralWeaveAPO-Setup.exe" /REPAIR=1
OutputDir={#Repo}\dist
OutputBaseFilename=AuralWeaveAPO-Setup-x64
SetupIconFile={#Repo}\src\AuralWeaveAPO.Desktop\Assets\AuralWeave.ico
WizardImageFile=assets\wizard-large.png
WizardSmallImageFile=assets\wizard-small.png
WizardStyle=modern
WizardResizable=yes
ShowLanguageDialog=no
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
ChangesAssociations=no
ChangesEnvironment=no
AllowNoIcons=yes
SetupLogging=yes
VersionInfoVersion=0.2.0.0
VersionInfoCompany={#MyPublisher}
VersionInfoDescription=AuralWeaveAPO Windows Installer and Repair
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
; Self-contained .NET 8 x64 WPF app; settings and presets remain user-owned.
Source: "{#Repo}\build\desktop\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,presets\*,settings\*"
Source: "{#Repo}\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "{#Repo}\docs\DESKTOP_UI.md"; DestDir: "{app}\docs"; Flags: ignoreversion
Source: "{#Repo}\docs\FILTER_PARITY_AND_DEPLOYMENT.md"; DestDir: "{app}\docs"; Flags: ignoreversion
Source: "{#Repo}\docs\INSTALLER.md"; DestDir: "{app}\docs"; Flags: ignoreversion

[Icons]
Name: "{group}\AuralWeaveAPO"; Filename: "{app}\{#MyAppExe}"; WorkingDir: "{app}"
Name: "{group}\Repair AuralWeaveAPO"; Filename: "{app}\Maintenance\AuralWeaveAPO-Setup.exe"; Parameters: "/REPAIR=1"; WorkingDir: "{app}"
Name: "{group}\Uninstall AuralWeaveAPO"; Filename: "{uninstallexe}"
Name: "{autodesktop}\AuralWeaveAPO"; Filename: "{app}\{#MyAppExe}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Launch AuralWeaveAPO"; Flags: postinstall nowait skipifsilent unchecked

[UninstallDelete]
; Installer-maintenance copy is ours, but presets, device settings and
; vendor audio/COM registrations must always remain untouched.
Type: files; Name: "{app}\Maintenance\AuralWeaveAPO-Setup.exe"

[Code]
var
  RepairMode: Boolean;

function InitializeSetup(): Boolean;
begin
  RepairMode := ExpandConstant('{param:REPAIR|0}') = '1';
  Result := True;
end;

procedure InitializeWizard();
begin
  if RepairMode then
  begin
    WizardForm.WelcomeLabel1.Caption := 'Repair AuralWeaveAPO';
    WizardForm.WelcomeLabel2.Caption :=
      'This maintenance operation restores the installed application files, ' +
      'Start Menu shortcuts, and Windows uninstall entry.' + #13#10 + #13#10 +
      'Existing device-specific Filters, presets, and audio settings are preserved.' + #13#10 + #13#10 +
      'Note: this does not install a signed Windows audio driver or activate ' +
      'the APO inside Windows Audio Engine.';
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  RunningSetup: String;
  RepairSetup: String;
begin
  if CurStep = ssPostInstall then
  begin
    RepairSetup := ExpandConstant('{app}\Maintenance\AuralWeaveAPO-Setup.exe');
    RunningSetup := ExpandConstant('{srcexe}');
    if not ForceDirectories(ExpandConstant('{app}\Maintenance')) then
    begin
      MsgBox('The repair folder could not be created. You can still repair ' +
             'by running the downloaded setup EXE again.', mbInformation, MB_OK);
      Exit;
    end;
    if CompareText(RunningSetup, RepairSetup) <> 0 then
    begin
      if not FileCopy(RunningSetup, RepairSetup, False) then
        MsgBox('AuralWeaveAPO was installed, but the local Repair executable ' +
               'could not be refreshed. Keep the setup EXE for future repairs.',
               mbInformation, MB_OK);
    end;
  end;
end;