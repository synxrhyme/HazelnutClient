# Prueft die Release-Skripte ohne Pi, Build und Internet: pwsh test\release_test.ps1
# ssh und scp arbeiten auf einem Ordner, die Website ist ein lokaler Python-Server.
$ErrorActionPreference = "Stop"
$app = Split-Path $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "hazelnut-release-test-$PID"
$global:PiHome = "$root\pi"
$windows = "$PiHome\Desktop\hazelnut\public\windows"

function global:ssh([string]$HostName, [string]$Command) {
    Push-Location $PiHome
    try { & "$env:ProgramFiles\Git\bin\bash.exe" -c $Command } finally { Pop-Location }
}
function global:scp {
    $target = Join-Path $PiHome ($args[-1] -replace '^[^:]+:', '')
    if ($global:BreakUpload) { Set-Content "$target\$(Split-Path $args[0] -Leaf)" "kaputt" }
    else { Copy-Item $args[0..($args.Count - 2)] $target }
    $global:LASTEXITCODE = 0
}
function Check([bool]$Ok, [string]$Name) { if (-not $Ok) { throw "FEHLER: $Name" }; Write-Host "ok  $Name" }
function CheckFails([scriptblock]$Command, [string]$Text, [string]$Name) {
    $message = ""
    try { & $Command *> $null } catch { $message = "$_" }
    Check ($message -like "*$Text*") "$Name ($message)"
}
function Set-Installer([string]$Version) {
    Set-Content "$root\repo\app\pubspec.yaml" "name: hazelnut`nversion: $Version"
    git -C "$root\repo" add -A
    git -C "$root\repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm $Version
    $out = "$root\repo\app\build\installer"
    New-Item -ItemType Directory $out -Force | Out-Null
    Copy-Item "$root\stub.dll" "$out\hazelnut-$Version-x64.exe"   # echte Programmdatei, sonst ist die Signatur "ungueltig"
    Add-Content "$out\hazelnut-$Version-x64.exe" $Version
    [ordered]@{ version = $Version; commit = "$(git -C "$root\repo" rev-parse --short HEAD)"; x64 = @{ exe = @{
        file = "hazelnut-$Version-x64.exe"; mb = 13; sha256 = (Get-FileHash "$out\hazelnut-$Version-x64.exe").Hash.ToLower() } } } |
        ConvertTo-Json -Depth 5 | Set-Content "$out\hazelnut-$Version-x64.json"
}

$server = $null
try {
    New-Item -ItemType Directory "$root\repo\app\lib", "$PiHome\Desktop\hazelnut\public" -Force | Out-Null
    Add-Type -TypeDefinition "public class Stub {}" -OutputAssembly "$root\stub.dll"
    git -C "$root\repo" init -q
    Copy-Item "$app\release_common.ps1", "$app\release_windows.ps1" "$root\repo\app"
    Set-Content "$root\repo\.gitignore" "build/"
    Set-Content "$root\repo\app\lib\main.dart" "// app"
    $port = Get-Random -Minimum 20000 -Maximum 40000
    $server = Start-Process python "-m http.server $port --bind 127.0.0.1 --directory `"$PiHome\Desktop\hazelnut\public`"" -PassThru -WindowStyle Hidden
    foreach ($i in 1..50) { try { Invoke-WebRequest "http://127.0.0.1:$port/" | Out-Null; break } catch { Start-Sleep -Milliseconds 100 } }
    $script = "$root\repo\app\release_windows.ps1"
    $site = "http://127.0.0.1:$port"
    $live = { Get-Content "$windows\latest.json" -Raw | ConvertFrom-Json }

    Set-Installer "1.0.2"
    $output = & $script -Site $site *>&1 | Out-String
    Check ($output -match "UNSIGNIERT" -and $output -match "Probelauf") "Probelauf warnt vor fehlender Signatur"
    Check (-not (Test-Path $windows)) "Probelauf legt nichts an"

    & $script -Upload -Site $site *> $null
    Check ((& $live).version -eq "1.0.2") "erster Release ist online"
    CheckFails { & $script -Upload -Site $site } "nicht neuer" "gleiche Version wird abgelehnt"

    Set-Installer "1.0.3"
    $global:BreakUpload = $true
    CheckFails { & $script -Upload -Site $site } "Pruefsumme der Datei auf der Website" "kaputter Upload wird nicht freigeschaltet"
    $global:BreakUpload = $false
    Check ((& $live).version -eq "1.0.2") "danach ist weiter die alte Version online"
    & $script -Upload -Site $site *> $null
    $list = Get-Content "$windows\versions.json" -Raw | ConvertFrom-Json
    Check ((& $live).version -eq "1.0.3" -and ($list.version -join ",") -eq "1.0.3,1.0.2") "zweiter Release, neueste zuerst"
    Check ($list[1].x64.exe.sha256.Length -eq 64) "aeltere Eintraege bleiben vollstaendig"
    Check (-not (Get-ChildItem $windows -Filter *.neu)) "keine Reste"

    Set-Installer "1.0.4"
    Add-Content "$root\repo\app\lib\main.dart" "// offen"
    CheckFails { & $script } "Erst committen" "offene Aenderungen"
    git -C "$root\repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qam offen
    CheckFails { & $script } "stammt aus" "Installer aus anderem Commit"
    Set-Installer "1.0.5"
    Add-Content "$root\repo\app\build\installer\hazelnut-1.0.5-x64.exe" "x"
    CheckFails { & $script } "passt nicht zur Pruefsumme" "veraenderte Datei"
    Remove-Item "$root\repo\app\build\installer\hazelnut-1.0.5-x64.exe"
    CheckFails { & $script } "fehlt" "fehlender Installer"
    Write-Host "Alles bestanden."
} finally {
    if ($server) { Stop-Process $server -ErrorAction SilentlyContinue }
    Remove-Item function:global:ssh, function:global:scp
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}
