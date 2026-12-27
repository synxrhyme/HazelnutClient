# Eine Version fuer Windows und Android aus demselben Commit. Ohne -Upload nur ein Probelauf.
# Vorher .\build_installer.ps1 ausfuehren und beide Apps testen. Ablauf: hazelnut-release-anleitung im Vault.
param([switch]$Upload)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
. .\release_common.ps1

# Was Android sicher scheitern liesse, bevor Windows online geht
if (-not (Test-Path android\key.properties)) { throw "android\key.properties fehlt. Releases nur im Haupt-Checkout HazelnutClient." }
if (-not (Test-Path prod.config.json)) { throw "prod.config.json fehlt." }
Assert-Committed lib, android, assets, pubspec.yaml, pubspec.lock, build.bat, ../packages
$old = Invoke-Checked { ssh raspi "cat Desktop/hazelnut/public/apk/latest.json" } "Der Pi ist nicht erreichbar."
Assert-Newer (Get-AppVersion) ($old -join "`n")

.\release_windows.ps1 -Upload:$Upload
if (-not $Upload) {
    Write-Host "Mit -Upload folgt danach Android: release.ps1 baut die APKs und stellt sie sofort online."
    return
}
try { .\release.ps1 }
catch { throw "Windows ist online, Android nicht. Ursache beheben, dann nur .\release.ps1 starten. $_" }
