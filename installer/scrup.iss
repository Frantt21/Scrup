; Scrup - instalador de Windows (Inno Setup 6).
;
; Compilar (requiere Inno Setup 6, https://jrsoftware.org/isinfo.php):
;   ISCC.exe installer\scrup.iss
;   # o desde la GUI: abrir el .iss y Build > Compile
;
; Se espera que el release ya esté firmado:
;   build\windows\x64\runner\Release\scrup.exe
; El instalador se firma con el mismo certificado (signtool.exe del Windows SDK;
; si no quieres firmar el setup, comenta la linea SetUpSignTool y SignTool).
;   ISCC.exe installer\scrup.iss /DSignWithSha1=FFCB1824E66DB027EF9D2E844EF5033C8F989933

#define MyAppName "Scrup"
; La versión la inyecta el workflow con /DMyAppVersion=... y
; /DMyAppVersionSuffix=+N. Los valores de aquí son solo el fallback local.
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef MyAppVersionSuffix
  #define MyAppVersionSuffix ""
#endif
#define MyAppPublisher "ForanlyDev"
#define MyAppExeName "scrup.exe"

[Setup]
AppId={{a9e7e68a-38d5-4912-9564-94b0e92fe815}
AppName={#MyAppName}
AppVersion={#MyAppVersion}{#MyAppVersionSuffix}
AppVerName={#MyAppName} {#MyAppVersion}{#MyAppVersionSuffix}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} {#MyAppVersion}{#MyAppVersionSuffix}
; Directorio de los artefactos de release (relativo al .iss: instaler/..).
SourceDir=..\build\windows\x64\runner\Release
OutputDir={#SourcePath}..\dist
OutputBaseFilename=Scrup-Setup-{#MyAppVersion}{#MyAppVersionSuffix}
SetupIconFile={#SourcePath}scrup.ico
; Licencia (GPL-3.0) mostrada durante la instalación {#SourcePath}..\LICENSE
LicenseFile={#SourcePath}..\LICENSE
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest

; Firma del setup.exe. El Sign Tool se define al compilar con ISCC (define +
; comando), p.ej.:
;   ISCC.exe installer\scrup.iss /DSignWithSha1=<thumb> ^
;     /Sscrupsign="C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe" sign /sha1 <thumb> /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 $f
; Sin /DSignWithSha1 el instalador se compila sin firmar.
#if defined(SignWithSha1)
SignTool=scrupsign
#endif

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el escritorio"; GroupDescription: "Iconos adicionales:"

[Files]
; scrup.exe ya firmado + DLLs del runtime al lado + data/ (Dart AOT y assets;
; icudtl.dat vive dentro de data/ en Flutter moderno).
Source: "{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "*.dll"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
Source: "data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
; Sidecars opcionales (yt-dlp/ffmpeg/deno) si se copiaron a Release\tools.
; En el workflow de release no se empaquetan: la app los descarga en runtime.
Source: "tools\*"; DestDir: "{app}\tools"; Flags: ignoreversion recursesubdirs createallsubdirs skipifsourcedoesntexist
; Copia de la licencia junto al ejecutable
Source: "{#SourcePath}..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Lanzar {#MyAppName}"; Flags: nowait postinstall skipifsilent