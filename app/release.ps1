# Neuer Release: version in pubspec.yaml erhoehen, committen, dann .\release.ps1
# Baut die APKs, prueft Version und Signatur und stellt sie auf https://hazelnut.synxrhyme.com/download
param(
    [string]$SshHost   = "raspi",
    [string]$RemoteDir = "Desktop/hazelnut/public/apk"   # relativ zum Home auf dem Pi
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# SHA-256 des Release-Zertifikats (oeffentlich). Ein anderer Key wuerde Updates bei allen Nutzern verhindern.
$ReleaseCert = "734e48a89f03ae0b0cdcdc74029a72d3fc3a0641996d1fbf1c60bb466522452e"

. .\release_common.ps1

$version = Get-AppVersion
$major, $minor, $patch = $version.Split(".") | ForEach-Object { [int]$_ }
$buildNumber = $major * 10000 + $minor * 100 + $patch   # steigt mit jeder Version, sonst lehnt Android Updates ab

Assert-Committed lib, android, assets, pubspec.yaml, pubspec.lock, build.bat, ../packages

$old = Invoke-Checked { ssh $SshHost "mkdir -p $RemoteDir && if [ -e $RemoteDir/latest.json ]; then cat $RemoteDir/latest.json; fi" } "Der Pi ist nicht erreichbar."
Assert-Newer $version ($old -join "`n")

$oldList = Invoke-Checked { ssh $SshHost "if [ -e $RemoteDir/versions.json ]; then cat $RemoteDir/versions.json; fi" } "Der Pi ist nicht erreichbar."

$outDir = "build\app\outputs\flutter-apk"
Remove-Item "$outDir\app-*-release.apk" -ErrorAction SilentlyContinue   # nie eine alte APK hochladen
Invoke-Checked { .\build.bat --build-number=$buildNumber } "Der Build ist fehlgeschlagen."

# Ohne diese Dateien sind Absturzberichte der Version nicht lesbar, der naechste Build ueberschreibt sie
New-Item -ItemType Directory "..\..\debug-symbols\$version" -Force | Out-Null
Copy-Item debug_info\* "..\..\debug-symbols\$version" -Force

$apksigner = Get-ChildItem "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat" |
    Sort-Object { [version]$_.Directory.Name } | Select-Object -Last 1
if (-not $apksigner) { throw "apksigner fehlt (Android SDK build-tools)." }

$staging = Join-Path ([IO.Path]::GetTempPath()) "hazelnut-release-$version"
Remove-Item $staging -Recurse -ErrorAction SilentlyContinue
New-Item -ItemType Directory $staging | Out-Null
$latest = [ordered]@{ version = $version; commit = "$(git rev-parse --short HEAD)" }
foreach ($abi in "arm64-v8a", "armeabi-v7a") {
    $apk = "$outDir\app-$abi-release.apk"
    $certs = Invoke-Checked { & $apksigner.FullName verify --print-certs $apk } "$apk ist nicht gueltig signiert."
    if (-not ($certs -match "certificate SHA-256 digest: $ReleaseCert")) { throw "$apk ist nicht mit dem Release-Key signiert." }
    $name = "hazelnut-$version-$abi.apk"
    Copy-Item $apk "$staging\$name"
    $latest[$abi] = [ordered]@{ file = $name; mb = [math]::Round((Get-Item $apk).Length / 1MB); sha256 = (Get-FileHash $apk).Hash.ToLower() }
}
$latestJson = $latest | ConvertTo-Json
[IO.File]::WriteAllText("$staging\latest.json", $latestJson)
[IO.File]::WriteAllText("$staging\versions.json", (New-VersionList $latestJson ($oldList -join "`n") ($old -join "`n")))

# latest.json zuletzt und per mv: Die Website zeigt die neue Version erst, wenn alles hochgeladen ist.
# Alte APKs bleiben liegen, die Website bietet sie als veraltet an.
Invoke-Checked { scp "$staging\hazelnut-$version-arm64-v8a.apk" "$staging\hazelnut-$version-armeabi-v7a.apk" "${SshHost}:$RemoteDir/" } "Der Upload ist fehlgeschlagen, die Website zeigt weiter die alte Version."
Invoke-Checked { scp "$staging\versions.json" "${SshHost}:$RemoteDir/versions.json.neu" } "Der Upload ist fehlgeschlagen, die Website zeigt weiter die alte Version."
Invoke-Checked { scp "$staging\latest.json" "${SshHost}:$RemoteDir/latest.json.neu" } "Der Upload ist fehlgeschlagen, die Website zeigt weiter die alte Version."
Invoke-Checked { ssh $SshHost "chmod 644 $RemoteDir/* && mv $RemoteDir/versions.json.neu $RemoteDir/versions.json && mv $RemoteDir/latest.json.neu $RemoteDir/latest.json" } "Das Freischalten ist fehlgeschlagen, die Website zeigt weiter die alte Version."
Remove-Item $staging -Recurse
Write-Host "Hazelnut $version ist online: https://hazelnut.synxrhyme.com/download"
