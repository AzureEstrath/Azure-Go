# Build a release folder + zip for Azure-Go (v6.0.5).
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\package_release.ps1
#   ... -Edition local        # local config.json package
#   ... -NoExport             # reuse existing build\Azure-Go-v<ver>-<edition>-win64\Azure.exe
# ASCII-only on purpose (Windows PowerShell 5.1 without BOM).

$Version = "6.0.5"
$Edition = "api"
$NoExport = $false
for ($i = 0; $i -lt $args.Count; $i++) {
    if ($args[$i] -eq "-Version" -and ($i + 1) -lt $args.Count) { $Version = [string]$args[$i + 1] }
    if ($args[$i] -eq "-Edition" -and ($i + 1) -lt $args.Count) { $Edition = ([string]$args[$i + 1]).ToLower() }
    if ($args[$i] -eq "-NoExport") { $NoExport = $true }
}
if ($Edition -notin @("api", "local")) { throw "Edition must be api or local" }

$Root = Split-Path $PSScriptRoot -Parent
$GameDir = Join-Path $Root "game"
$BuildDir = Join-Path $Root "build"
$PkgName = "Azure-Go-v$Version-$Edition-win64"
$PkgDir = Join-Path $BuildDir $PkgName
$ZipPath = Join-Path $BuildDir ($PkgName + ".zip")
$ExePath = Join-Path $PkgDir "Azure.exe"

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

if (-not (Test-Path $ExePath)) {
    $NoExport = $false
}

if (-not $NoExport) {
    $GodotCandidates = @(
        $(if ($env:GODOT_EXE) { $env:GODOT_EXE } else { $null }),
        "D:\Godot\4.6.3\Godot_v4.6.3-stable_win64.exe",
        "d:\Godot\Godot_v4.6.3-stable_win64.exe"
    ) | Where-Object { $_ }
    $Godot = ($GodotCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1)
    if (-not $Godot) { throw "Godot 4.6.3 not found; set GODOT_EXE" }
    if (Test-Path $PkgDir) { Remove-Item -Recurse -Force $PkgDir }
    New-Item -ItemType Directory -Force -Path $PkgDir | Out-Null
    Write-Host "[pkg] exporting Azure.exe -> $ExePath"
    & $Godot --headless --path $GameDir --export-release "Windows Desktop" $ExePath | Out-Host
    if (-not (Test-Path $ExePath)) { throw "Godot export failed (exit=$LASTEXITCODE)" }
    if ($LASTEXITCODE -ne 0) { Write-Host "[pkg] warning: Godot exit code $LASTEXITCODE but exe was produced" }
}

# Assets / docs
foreach ($name in @("Azure.vrm", "Bordeaux.vrm", "Snowink.vrm", "LICENSE", "TECHNICAL.md", "INNOVATION.md")) {
    $src = Join-Path $Root $name
    if (Test-Path $src) { Copy-Item -Force $src (Join-Path $PkgDir $name) }
}
$cfgSrc = if ($Edition -eq "api") { Join-Path $GameDir "config.api.json" } else { Join-Path $GameDir "config.json" }
Copy-Item -Force $cfgSrc (Join-Path $PkgDir "config.json")

$DocDir = Join-Path $PkgDir "docs"
New-Item -ItemType Directory -Force -Path $DocDir | Out-Null
foreach ($d in @("API_MODE.md", "IMPLEMENTATION_METHODS.md", "PROJECT_MAP.md", "LEARNING_AND_UPGRADE.md")) {
    $src = Join-Path (Join-Path $Root "docs") $d
    if (Test-Path $src) { Copy-Item -Force $src (Join-Path $DocDir $d) }
}
$readmeSrc = if ($Edition -eq "api") {
    Join-Path (Join-Path $Root "docs") "RELEASE_README_v6.0.5-api.txt"
} else {
    Join-Path (Join-Path $Root "docs") "RELEASE_README_v6.0.5-local.txt"
}
if (Test-Path $readmeSrc) { Copy-Item -Force $readmeSrc (Join-Path $PkgDir "README.txt") }
else { Copy-Item -Force (Join-Path $Root "README.md") (Join-Path $PkgDir "README.txt") }

# Zip
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
Write-Host "[pkg] compressing -> $ZipPath"
Compress-Archive -Path (Join-Path $PkgDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal

$hashDir = (Get-FileHash -Algorithm SHA256 $ExePath).Hash.ToUpper()
$hashZip = (Get-FileHash -Algorithm SHA256 $ZipPath).Hash.ToUpper()
$sums = Join-Path $BuildDir "SHA256SUMS.txt"
Add-Content -Encoding ASCII -Path $sums -Value ("SHA256  {0}  {1}/Azure.exe" -f $hashDir, $PkgName)
Add-Content -Encoding ASCII -Path $sums -Value ("SHA256  {0}  {1}.zip" -f $hashZip, $PkgName)
Write-Host "[pkg] done: $PkgDir"
Write-Host "[pkg] zip : $ZipPath ($([math]::Round((Get-Item $ZipPath).Length / 1MB, 1)) MB)"
