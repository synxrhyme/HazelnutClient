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

function Invoke-Checked([scriptblock]$Command, [string]$ErrorText) {
    & $Command
    if ($LASTEXITCODE -ne 0) { throw $ErrorText }
}

# versions.json fuer die Versionsauswahl der Website: je Version ein Eintrag im Format von latest.json, neueste zuerst.
# Ohne vorhandene Liste kommt wenigstens die bisher veroeffentlichte Version mit hinein.
function New-VersionList([string]$LatestJson, [string]$OldListJson, [string]$OldLatestJson) {
    $source = if ($OldListJson) { $OldListJson } else { $OldLatestJson }
    $new = $LatestJson | ConvertFrom-Json
    $rest = if ($source) { $source | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.version -ne $new.version } }
    $sorted = @($new) + @($rest) | Where-Object { $_ } | Sort-Object { [version]$_.version } -Descending
    "[" + (@($sorted | ForEach-Object { ConvertTo-Json $_ }) -join ",`n") + "]"
}

$match = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+)\.(\d{1,2})\.(\d{1,2})\s*$'
if (-not $match) { throw "version in pubspec.yaml muss die Form 1.2.3 haben." }
$major, $minor, $patch = $match.Matches[0].Groups[1..3].Value | ForEach-Object { [int]$_ }
$version = "$major.$minor.$patch"
$buildNumber = $major * 10000 + $minor * 100 + $patch   # steigt mit jeder Version, sonst lehnt Android Updates ab

$dirty = git status --porcelain -- lib android assets pubspec.yaml pubspec.lock build.bat ../packages
if ($LASTEXITCODE -ne 0) { throw "git status ist fehlgeschlagen." }
if ($dirty) { throw "Erst committen, sonst landet unfertiger Code im Release:`n$($dirty -join "`n")" }

$old = Invoke-Checked { ssh $SshHost "mkdir -p $RemoteDir && if [ -e $RemoteDir/latest.json ]; then cat $RemoteDir/latest.json; fi" } "Der Pi ist nicht erreichbar."
if ($old) {
    $oldVersion = ($old -join "`n" | ConvertFrom-Json).version
    if ([version]$version -le [version]$oldVersion) {
        throw "Version $version ist nicht neuer als die veroeffentlichte $oldVersion. Erst version in pubspec.yaml erhoehen."
    }
}

$oldList = Invoke-Checked { ssh $SshHost "if [ -e $RemoteDir/versions.json ]; then cat $RemoteDir/versions.json; fi" } "Der Pi ist nicht erreichbar."

$outDir = "build\app\outputs\flutter-apk"
Remove-Item "$outDir\app-*-release.apk" -ErrorAction SilentlyContinue   # nie eine alte APK hochladen
Invoke-Checked { .\build.bat --build-number=$buildNumber } "Der Build ist fehlgeschlagen."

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
