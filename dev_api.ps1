# Azure-Go API edition launcher (v6.0.5)
#
# Starts only: KataGo service (optional/remote) + FastAPI backends using game\config.api.json.
# No local LLM / TTS / VLM process is started; those are served by cloud APIs.
# Local embedding and OCR stay available (lightweight models).
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1
#   powershell ... -File .\dev_api.ps1 -NoGame
#   powershell ... -File .\dev_api.ps1 -NoKataGo -Assistant azure
#   powershell ... -File .\dev_api.ps1 -Stop
#
# API keys can be set as environment variables before running:
#   AZURE_LLM_API_KEY, AZURE_TTS_API_KEY, AZURE_VLM_API_KEY
#   AZURE_EMBED_BASE_URL / AZURE_EMBED_MODEL / AZURE_EMBED_API_KEY (optional cloud embedding)
#   AZURE_KATAGO_URL / AZURE_KATAGO_TOKEN (remote KataGo service)

$NoGame   = $args -contains "-NoGame"
$Stop     = $args -contains "-Stop"
$NoKataGo = $args -contains "-NoKataGo"
$Assistant = "azure"
$AssistantExplicit = $false
for ($i = 0; $i -lt $args.Count; $i++) {
    if ($args[$i] -eq "-Assistant" -and ($i + 1) -lt $args.Count) {
        $Assistant = [string]$args[$i + 1]
        $AssistantExplicit = $true
    }
}
if ($Assistant -notin @("azure", "bordeaux", "snowink")) { $Assistant = "azure" }
$env:COMPASSISTANT_ASSISTANT = $Assistant
$env:AZURE_ASSISTANT = $Assistant

$Root = $PSScriptRoot
$CfgPath = Join-Path $Root "game\config.api.json"
$BackendPorts = @{ "azure" = 8000; "bordeaux" = 8001; "snowink" = 8002 }
$AssistantOrder = @("azure", "bordeaux", "snowink")
$LogDir = Join-Path $Root "backend\logs"
$PidFile = Join-Path $LogDir "dev_api_pids.json"
$GodotCandidates = @(
    $(if ($env:GODOT_EXE) { $env:GODOT_EXE } else { $null }),
    "D:\Godot\4.6.3\Godot_v4.6.3-stable_win64.exe",
    "d:\Godot\Godot_v4.6.3-stable_win64.exe"
) | Where-Object { $_ }
$GodotExe = ($GodotCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1)
if (-not $GodotExe) { $GodotExe = "D:\Godot\4.6.3\Godot_v4.6.3-stable_win64.exe" }
$KataPort = 8100
$AssetRoot = if ($env:AZURE_ASSET_ROOT) { $env:AZURE_ASSET_ROOT } else { Split-Path $Root -Parent }
$LegacyRoot = "D:\KataGo"

function Asset-Path([string]$rel) {
    $p = Join-Path $AssetRoot $rel
    if (Test-Path $p) { return $p }
    $q = Join-Path $LegacyRoot $rel
    if (Test-Path $q) { return $q }
    return $p
}
$KataGoExe   = if ($env:KATAGO_EXE)   { $env:KATAGO_EXE }   else { Asset-Path "bin\katago\katago.exe" }
$KataGoModel = if ($env:KATAGO_MODEL) { $env:KATAGO_MODEL } else { Asset-Path "models\model-b18c384nbt.bin.gz" }
$KataGoCfg   = if ($env:KATAGO_CONFIG){ $env:KATAGO_CONFIG}else { Asset-Path "bin\katago\analysis_example.cfg" }

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

if (-not (Test-Path $CfgPath)) {
    Write-Host "[api] missing config: $CfgPath"
    exit 1
}

function Test-Url([string]$url, [string]$pattern = "", [int]$timeout = 2) {
    try {
        $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec $timeout -Uri $url
        if ($r.StatusCode -ne 200) { return $false }
        if ($pattern -ne "") { return $r.Content -match $pattern }
        return $true
    } catch { return $false }
}

function Get-Health([int]$port) {
    try {
        $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 -Uri "http://127.0.0.1:$port/api/health"
        if ($r.StatusCode -eq 200) { return ($r.Content | ConvertFrom-Json) }
    } catch { }
    return $null
}

function Wait-Url([string]$url, [string]$pattern, [int]$seconds, [string]$label) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        if (Test-Url $url $pattern 3) { Write-Host "      $label ready"; return $true }
        Start-Sleep -Milliseconds 500
    }
    Write-Host "      [timeout] $label not ready: $url"
    return $false
}

function Stop-Port([int]$port) {
    $c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { try { Stop-Process -Id $c.OwningProcess -Force } catch { } }
}

if ($Stop) {
    # Only stop processes this API launcher started (recorded PIDs); never kill the local edition services.
    if (Test-Path $PidFile) {
        try {
            $pids = Get-Content $PidFile -Raw | ConvertFrom-Json
            foreach ($p in $pids) {
                try { Stop-Process -Id ([int]$p) -Force -ErrorAction SilentlyContinue } catch { }
            }
        } catch { }
        Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    }
    Write-Host "[api] stopped (only PIDs recorded by dev_api.ps1)"
    exit 0
}

$started = @()

# [1/3] KataGo service (skip if remote AZURE_KATAGO_URL is set or -NoKataGo)
$RemoteKata = [string]$env:AZURE_KATAGO_URL
if ($NoKataGo -or $RemoteKata -ne "") {
    Write-Host "[1/3] KataGo: using remote / skipped ($RemoteKata)"
} elseif (Test-Url "http://127.0.0.1:$KataPort/health" "ready") {
    Write-Host "[1/3] KataGo service ready: http://127.0.0.1:$KataPort"
} elseif ((Test-Path $KataGoExe) -and (Test-Path $KataGoModel) -and (Test-Path $KataGoCfg)) {
    Write-Host "[1/3] starting KataGo service..."
    $argv = @("-m", "katago_service.server", "--port", "$KataPort",
              "--katago-exe", $KataGoExe, "--model", $KataGoModel, "--config", $KataGoCfg,
              "--analysis-threads", "1")
    $p = Start-Process -FilePath "python" -ArgumentList $argv -WorkingDirectory $Root -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $LogDir "katago_service.out.log") `
        -RedirectStandardError (Join-Path $LogDir "katago_service.err.log")
    $started += $p.Id
} else {
    Write-Host "[1/3] KataGo binary/model not found; set AZURE_KATAGO_URL to a remote service"
}

# [2/3] Backends (API config)
$env:AZURE_CONFIG = $CfgPath
$ApiCfg = Get-Content -Encoding UTF8 -Raw $CfgPath | ConvertFrom-Json
$ExpectedLlm = ([string]$ApiCfg.llm_base_url).Trim().TrimEnd("/")
$waitTarget = $AssistantExplicit -or $NoGame
foreach ($asst in $AssistantOrder) {
    $port = [int]$BackendPorts[$asst]
    $env:COMPASSISTANT_ASSISTANT = $asst
    $env:COMPASSISTANT_PORT = "$port"
    $h = Get-Health $port
    if ($h -and $h.assistant -eq $asst) {
        $runningLlm = ([string]$h.llm_url).Trim().TrimEnd("/")
        if ($runningLlm -ne $ExpectedLlm) {
            Write-Host "[api] port $port already serves '$asst' with llm_url=$runningLlm"
            Write-Host "      config.api.json expects llm_url=$ExpectedLlm -> stop local edition services first:"
            Write-Host "      powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_local.ps1 -Stop"
            exit 1
        }
        Write-Host "[2/3] backend $asst already ready (API config): http://127.0.0.1:$port"
        continue
    }
    if ($h -and $h.assistant -and $h.assistant -ne $asst) {
        Write-Host "[api] port $port is occupied by assistant '$($h.assistant)' (expected '$asst'); stop it first"
        exit 1
    }
    $suffix = if ($asst -eq "azure") { "" } else { "_" + $asst }
    $p = Start-Process -FilePath "python" -ArgumentList @("-u", "-m", "app.main") `
        -WorkingDirectory (Join-Path $Root "backend") -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $LogDir ("backend" + $suffix + ".out.log")) `
        -RedirectStandardError (Join-Path $LogDir ("backend" + $suffix + ".err.log"))
    $started += $p.Id
    if ($asst -eq $Assistant -and $waitTarget) {
        if (-not (Wait-Url "http://127.0.0.1:$port/api/health" ('"assistant"\s*:\s*"' + $asst + '"') 180 "backend $asst")) {
            Write-Host "[api] backend $asst failed to start; see $LogDir\backend$suffix.err.log"
            $started | ConvertTo-Json -Compress | Out-File -Encoding utf8 $PidFile
            exit 1
        }
    }
}

$started | ConvertTo-Json -Compress | Out-File -Encoding utf8 $PidFile
Write-Host ""
Write-Host "API edition service status:"
Write-Host ("  KataGo   http://127.0.0.1:$KataPort " + $(if ($RemoteKata -ne "") { "(remote)" } elseif (Test-Url "http://127.0.0.1:$KataPort/health" "ready") { "ready" } else { "warming / unavailable" }))
foreach ($asst in $AssistantOrder) {
    $port = [int]$BackendPorts[$asst]
    $h = Get-Health $port
    if ($h -and $h.assistant -eq $asst) {
        $mode = if ((([string]$h.llm_url).Trim().TrimEnd("/")) -eq $ExpectedLlm) { "ready (API)" } else { "ready (NON-API: $($h.llm_url))" }
    } else { $mode = "starting" }
    Write-Host ("  {0,-8} http://127.0.0.1:{1}/api/health {2}" -f $asst, $port, $mode)
}
Write-Host ""

if ($NoGame) {
    Write-Host "-NoGame: services only. Stop with: powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1 -Stop"
    exit 0
}
if (-not (Test-Path $GodotExe)) {
    Write-Host "[api] Godot not found: $GodotExe (services are running)"
    exit 0
}
Write-Host "Starting game (API config)..."
$env:AZURE_GAME_CONFIG = $CfgPath
$env:AZURE_SERVICES_MANAGED = "1"
$gameArgs = @("--path", (Join-Path $Root "game"), "--")
if ($AssistantExplicit) { $gameArgs += "--assistant=$Assistant" }
$g = Start-Process -FilePath $GodotExe -ArgumentList $gameArgs -PassThru
$started += $g.Id
$started | ConvertTo-Json -Compress | Out-File -Encoding utf8 $PidFile
Write-Host "Started. Stop with: powershell -NoProfile -ExecutionPolicy Bypass -File .\dev_api.ps1 -Stop"
