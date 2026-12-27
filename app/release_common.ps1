# Gemeinsame Teile von release.ps1 (Android) und release_windows.ps1, per Punkt eingebunden.

function Invoke-Checked([scriptblock]$Command, [string]$ErrorText) {
    & $Command
    if ($LASTEXITCODE -ne 0) { throw $ErrorText }
}

function Get-AppVersion {
    $match = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+)\.(\d{1,2})\.(\d{1,2})\s*$'
    if (-not $match) { throw "version in pubspec.yaml muss die Form 1.2.3 haben." }
    ($match.Matches[0].Groups[1..3].Value | ForEach-Object { [int]$_ }) -join "."
}

function Get-Uncommitted([string[]]$Paths) {
    $dirty = git status --porcelain -- $Paths
    if ($LASTEXITCODE -ne 0) { throw "git status ist fehlgeschlagen." }
    $dirty
}

function Assert-Committed([string[]]$Paths) {
    $dirty = Get-Uncommitted $Paths
    if ($dirty) { throw "Erst committen, sonst landet unfertiger Code im Release:`n$($dirty -join "`n")" }
}

function Assert-Newer([string]$Version, [string]$OldLatestJson) {
    if (-not $OldLatestJson) { return }
    $oldVersion = ($OldLatestJson | ConvertFrom-Json).version
    if ([version]$Version -le [version]$oldVersion) {
        throw "Version $Version ist nicht neuer als die veroeffentlichte $oldVersion. Erst version in pubspec.yaml erhoehen."
    }
}

# versions.json fuer die Versionsauswahl der Website: je Version ein Eintrag im Format von latest.json, neueste zuerst.
# Ohne vorhandene Liste kommt wenigstens die bisher veroeffentlichte Version mit hinein.
function New-VersionList([string]$LatestJson, [string]$OldListJson, [string]$OldLatestJson) {
    $source = if ($OldListJson) { $OldListJson } else { $OldLatestJson }
    $new = $LatestJson | ConvertFrom-Json
    $rest = if ($source) { $source | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.version -ne $new.version } }
    $sorted = @($new) + @($rest) | Where-Object { $_ } | Sort-Object { [version]$_.version } -Descending
    "[" + (@($sorted | ForEach-Object { ConvertTo-Json $_ -Depth 5 }) -join ",`n") + "]"
}

# Alles, was in den Windows-Installer einfliesst
function Get-WindowsPaths { "lib", "windows", "assets", "pubspec.yaml", "pubspec.lock", "build_installer.ps1", "release_common.ps1", "../packages" }
