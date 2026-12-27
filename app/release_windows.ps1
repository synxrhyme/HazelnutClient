# Prueft den Installer aus build_installer.ps1 und zeigt, was hochgeladen wuerde. Erst -Upload stellt ihn auf
# https://hazelnut.synxrhyme.com/download. Baut nichts, damit genau die getestete Datei online geht.
param(
    [switch]$Upload,
    [string]$SshHost   = "raspi",
    [string]$RemoteDir = "Desktop/hazelnut/public/windows",   # relativ zum Home auf dem Pi
    [string]$Site      = "https://hazelnut.synxrhyme.com"
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
. .\release_common.ps1

$version = Get-AppVersion
Assert-Committed (Get-WindowsPaths)

$name = "hazelnut-$version-x64"
$setup = "build\installer\$name.exe"
if (-not (Test-Path $setup) -or -not (Test-Path "build\installer\$name.json")) {
    throw "Der Installer fuer $version fehlt. Erst .\build_installer.ps1 ausfuehren und testen."
}
$latestJson = Get-Content "build\installer\$name.json" -Raw
$entry = $latestJson | ConvertFrom-Json
$file = $entry.x64.exe
$head = "$(git rev-parse --short HEAD)"
if ($entry.version -ne $version -or $file.file -ne "$name.exe") { throw "$name.json gehoert nicht zu Version $version." }
if ($entry.commit -ne $head) { throw "Der Installer stammt aus $($entry.commit), ausgecheckt ist $head. Neu bauen und testen." }
if ((Get-FileHash $setup).Hash -ne $file.sha256) { throw "$name.exe passt nicht zur Pruefsumme in $name.json. Neu bauen und testen." }

$signature = Get-AuthenticodeSignature $setup
switch ($signature.Status) {
    "Valid"     { Write-Host "Signiert von $($signature.SignerCertificate.Subject)" }
    "NotSigned" { Write-Warning "UNSIGNIERT: Windows warnt beim Start des Installers vor einem unbekannten Herausgeber." }
    default     { throw "Die Signatur von $name.exe ist ungueltig: $($signature.StatusMessage)" }
}

$old = Invoke-Checked { ssh $SshHost "if [ -e $RemoteDir/latest.json ]; then cat $RemoteDir/latest.json; fi" } "Der Pi ist nicht erreichbar."
$oldList = Invoke-Checked { ssh $SshHost "if [ -e $RemoteDir/versions.json ]; then cat $RemoteDir/versions.json; fi" } "Der Pi ist nicht erreichbar."
Assert-Newer $version ($old -join "`n")
$versionsJson = New-VersionList $latestJson ($oldList -join "`n") ($old -join "`n")

Write-Host "Hazelnut $version fuer Windows aus $head, $($file.mb) MB, SHA-256 $($file.sha256)"
Write-Host "Versionen danach: $(($versionsJson | ConvertFrom-Json | ForEach-Object { $_.version }) -join ', ')"
if (-not $Upload) {
    Write-Host "Probelauf, nichts hochgeladen. Veroeffentlichen mit -Upload."
    return
}

$staging = Join-Path ([IO.Path]::GetTempPath()) "hazelnut-release-windows-$version"
Remove-Item $staging -Recurse -ErrorAction SilentlyContinue
New-Item -ItemType Directory $staging | Out-Null
[IO.File]::WriteAllText("$staging\latest.json", $latestJson)
[IO.File]::WriteAllText("$staging\versions.json", $versionsJson)

# latest.json zuletzt und per mv: Die Website zeigt die neue Version erst, wenn der Installer dort nachweislich heil ankommt.
$failed = "ist fehlgeschlagen, die Website zeigt weiter die alte Version."
Invoke-Checked { ssh $SshHost "mkdir -p $RemoteDir" } "Der Pi ist nicht erreichbar."
Invoke-Checked { scp $setup "${SshHost}:$RemoteDir/" } "Der Upload $failed"
Invoke-Checked { ssh $SshHost "chmod 755 $RemoteDir && chmod 644 $RemoteDir/$name.exe" } "Der Upload $failed"
Invoke-WebRequest "$Site/windows/$name.exe" -OutFile "$staging\live.exe"
if ((Get-FileHash "$staging\live.exe").Hash -ne $file.sha256) { throw "Die Pruefsumme der Datei auf der Website stimmt nicht. Sie zeigt weiter die alte Version." }
Invoke-Checked { scp "$staging\versions.json" "${SshHost}:$RemoteDir/versions.json.neu" } "Der Upload $failed"
Invoke-Checked { scp "$staging\latest.json" "${SshHost}:$RemoteDir/latest.json.neu" } "Der Upload $failed"
Invoke-Checked { ssh $SshHost "chmod 644 $RemoteDir/*.neu && mv $RemoteDir/versions.json.neu $RemoteDir/versions.json && mv $RemoteDir/latest.json.neu $RemoteDir/latest.json" } "Das Freischalten $failed"
Remove-Item $staging -Recurse
Write-Host "Hazelnut $version fuer Windows ist online: $Site/download?platform=windows"
