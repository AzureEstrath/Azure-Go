﻿﻿﻿﻿﻿﻿﻿﻿﻿﻿﻿param(
    [string]$SiteDir = "$PSScriptRoot\..\site",
    [switch]$SkipVerify
)
# 把本地共享日程页发布到已绑定的 Vercel 项目（xn--7ct857a0qo.life）。
# 首次使用先执行：vercel login；之后运行本脚本即可。
#
# 本机校园网会把 api.vercel.com 解析到不可达的 76.76.21.21；Vercel 官网边缘 IP
# 可以正常承载 API。脚本先测直连，不通时自动拉起 tools/vercel_api_proxy.py
# （只重映射 api.vercel.com，发布结束自动关闭），不改 hosts、不改系统代理。
# PowerShell 5 会把 native stderr 包成错误记录；vercel.ps1 的进度输出常走 stderr，
# 用 Stop 会在 whoami / deploy 之前就终止脚本。这里用 Continue + 显式检查 exit code。
$ErrorActionPreference = "Continue"
if (-not (Test-Path (Join-Path $SiteDir "index.html"))) {
    throw "找不到网页目录：$SiteDir"
}
$proxyScript = Join-Path $PSScriptRoot "vercel_api_proxy.py"
$proxyProc = $null
$proxyWasRunning = $false
$oldHttpsProxy = $env:HTTPS_PROXY
$oldHttpProxy = $env:HTTP_PROXY
$oldNoProxy = $env:NO_PROXY

function Test-VercelApiDirect {
    $code = & curl.exe -s -o NUL -w "%{http_code}" --max-time 5 "https://api.vercel.com/v2/user" 2>$null
    return ($LASTEXITCODE -eq 0 -and $code -match '^\d{3}$')
}

try {
    Set-Location $SiteDir
    if (-not (Test-VercelApiDirect)) {
        if (-not (Test-Path $proxyScript)) {
            throw "直连 api.vercel.com 失败，且找不到网络绕行脚本：$proxyScript"
        }
        $proxyWasRunning = [bool](Get-NetTCPConnection -LocalPort 8899 -State Listen -ErrorAction SilentlyContinue)
        if (-not $proxyWasRunning) {
            Write-Host "[publish] api.vercel.com 直连不可达，启动临时本地代理（127.0.0.1:8899）…"
            $pOut = Join-Path $env:TEMP "vercel_api_proxy.out.log"
            $pErr = Join-Path $env:TEMP "vercel_api_proxy.err.log"
            $proxyProc = Start-Process -FilePath "python" -ArgumentList @($proxyScript) `
                -WindowStyle Hidden -PassThru `
                -RedirectStandardOutput $pOut -RedirectStandardError $pErr
            Start-Sleep -Seconds 2
        }
        $env:HTTPS_PROXY = "http://127.0.0.1:8899"
        $env:HTTP_PROXY = "http://127.0.0.1:8899"
        $env:NO_PROXY = "127.0.0.1,localhost"
        if (-not (Test-VercelApiDirect)) {
            throw "本地代理已启动，但 api.vercel.com 仍不可达；查看 $pErr"
        }
        Write-Host "[publish] 代理就绪。"
    } else {
        Write-Host "[publish] api.vercel.com 直连正常。"
    }

    # 网络就绪后才查登录：api.vercel.com 不可达时 whoami 会误报为「未登录」。
    Write-Host "[publish] 检查 Vercel 登录状态…"
    $who = & vercel whoami 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "Vercel 未登录或登录已失效。请先运行：vercel login（$($who.Trim())）"
    }

    Write-Host "[publish] 正在发布共享日程页到 Vercel…"
    $deployOut = & vercel deploy --prod --yes 2>&1 | Out-String
    $code = $LASTEXITCODE
    ($deployOut -split "`n" | Select-Object -Last 8) | ForEach-Object { Write-Host $_ }
    if ($code -ne 0) {
        throw "vercel deploy 失败（exit $code）"
    }

    if (-not $SkipVerify) {
        Write-Host "[publish] 核对线上文件…"
        $s = Invoke-RestMethod -UseBasicParsing -TimeoutSec 25 -Uri "https://xn--7ct857a0qo.life/schedule.json"
        $m = Invoke-RestMethod -UseBasicParsing -TimeoutSec 25 -Uri "https://xn--7ct857a0qo.life/messages.json"
        Write-Host ("[publish] 线上日程 {0} 条，留言 {1} 条。" -f @($s.items).Count, @($m.messages).Count)
    }
    Write-Host "[publish] 完成：https://xn--7ct857a0qo.life/"
}
finally {
    if ($proxyProc -and -not $proxyWasRunning) {
        try { if (-not $proxyProc.HasExited) { Stop-Process -Id $proxyProc.Id -Force } } catch { }
    }
    if ($null -eq $oldHttpsProxy) { Remove-Item Env:HTTPS_PROXY -ErrorAction SilentlyContinue } else { $env:HTTPS_PROXY = $oldHttpsProxy }
    if ($null -eq $oldHttpProxy) { Remove-Item Env:HTTP_PROXY -ErrorAction SilentlyContinue } else { $env:HTTP_PROXY = $oldHttpProxy }
    if ($null -eq $oldNoProxy) { Remove-Item Env:NO_PROXY -ErrorAction SilentlyContinue } else { $env:NO_PROXY = $oldNoProxy }
}
