# Baut die Windows-App und daraus build\installer\hazelnut-<Version>-x64.exe, daneben den passenden Eintrag
# fuer windows/latest.json und windows/versions.json auf der Website.
# Braucht Visual Studio 2022 und Inno Setup 6. Laedt nichts hoch.
param([switch]$SkipBuild)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$match = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\s*$'
if (-not $match) { throw "version in pubspec.yaml muss die Form 1.2.3 haben." }
$version = $match.Matches[0].Groups[1].Value

$iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw "Inno Setup 6 fehlt: winget install JRSoftware.InnoSetup" }

if (-not $SkipBuild) {
    if (-not (Test-Path prod.config.json)) { throw "prod.config.json fehlt." }
    flutter build windows --release --dart-define-from-file=prod.config.json
    if ($LASTEXITCODE -ne 0) { throw "Der Build ist fehlgeschlagen." }
}

# Nur was die App zur Laufzeit braucht, dazu die Visual-C++-Laufzeit fuer PCs ohne Entwicklerwerkzeuge
$out = "$PSScriptRoot\build\installer"
$files = "$out\files"
Remove-Item $files -Recurse -ErrorAction SilentlyContinue
New-Item -ItemType Directory $files | Out-Null
$release = "build\windows\x64\runner\Release"
Copy-Item "$release\hazelnut.exe", "$release\*.dll", "$release\data" $files -Recurse
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" | Sort-Object FullName | Select-Object -Last 1
if (-not $crt) { throw "Die Visual-C++-Laufzeit fehlt in Visual Studio." }
"msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll" | ForEach-Object { Copy-Item "$($crt.FullName)\$_" $files }

# Signieren: hier hazelnut.exe, nach ISCC die Setup-Datei
$name = "hazelnut-$version-x64"
& $iscc /Qp "/DAppVersion=$version" "/DSourceDir=$files" "/DOutDir=$out" "/DOutName=$name" windows\installer\hazelnut.iss
if ($LASTEXITCODE -ne 0) { throw "Inno Setup ist fehlgeschlagen." }

$setup = Get-Item "$out\$name.exe"
$hash = (Get-FileHash $setup).Hash.ToLower()
$entry = [ordered]@{ version = $version; commit = "$(git rev-parse --short HEAD)"
    x64 = [ordered]@{ exe = [ordered]@{ file = $setup.Name; mb = [math]::Round($setup.Length / 1MB); sha256 = $hash } } }
[IO.File]::WriteAllText("$out\$name.json", ($entry | ConvertTo-Json -Depth 5))
Write-Host ("{0}`n{1:N1} MB, SHA-256 {2}" -f $setup.FullName, ($setup.Length / 1MB), $hash)
