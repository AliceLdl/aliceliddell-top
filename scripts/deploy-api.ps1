# deploy-api.ps1 —— 部署 /api/resistance 这个独立 Worker（含 D1 绑定与 zone 路由）
#
# 背景：本站主站是 Cloudflare **Workers 静态资源**（不是 Pages）。
#      仓库里放 `functions/` 会被构建忽略/导致构建失败，所以 API 单独做成 Worker：
#        Worker 名：aliceliddell-resistance-api
#        路由：      aliceliddell.top/api/*  → 该 Worker
#        绑定：      RESISTANCE_DB (D1: aliceliddell-resistance)
#
# 用法（PowerShell）：
#   $env:CLOUDFLARE_API_TOKEN = '<token>'   # 需要 Workers:Edit、Workers Routes:Edit、D1:Edit、Account:Read
#   .\scripts\deploy-api.ps1
#
# 可选参数：
#   -AccountId <hex32>   默认自动取第一个账号
#   -Zone      <名字>    默认 aliceliddell.top
#   -WorkerName <名字>   默认 aliceliddell-resistance-api
#   -DbName     <名字>   默认 aliceliddell-resistance
#   -SkipRoutes          只更新脚本，不动路由

[CmdletBinding()]
param(
  [string]$AccountId,
  [string]$Zone = 'aliceliddell.top',
  [string]$WorkerName = 'aliceliddell-resistance-api',
  [string]$DbName = 'aliceliddell-resistance',
  [switch]$SkipRoutes
)

$ErrorActionPreference = 'Continue'
$Site = Split-Path -Parent $PSScriptRoot
$Token = $env:CLOUDFLARE_API_TOKEN
if (-not $Token) { Write-Host '缺少 CLOUDFLARE_API_TOKEN' -ForegroundColor Red; exit 1 }
$Api = 'https://api.cloudflare.com/client/v4'
$H = @{ Authorization = "Bearer $Token"; 'Content-Type' = 'application/json' }

function Cf([string]$Method, [string]$Path, $Body) {
  try {
    if ($null -ne $Body) {
      $json = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 10 -Compress }
      $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
      return Invoke-RestMethod -Method $Method -Uri "$Api$Path" -Headers $H -Body $bytes -TimeoutSec 120
    }
    return Invoke-RestMethod -Method $Method -Uri "$Api$Path" -Headers $H -TimeoutSec 120
  } catch {
    $d = ''
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $d = $_.ErrorDetails.Message }
    Write-Host ("API 失败 {0} {1} -> {2} {3}" -f $Method, $Path, $_.Exception.Message, $d) -ForegroundColor Red
    return $null
  }
}

# --- 账号 / zone / D1 ---
if (-not $AccountId) {
  $acc = Cf 'GET' '/accounts'
  if (-not $acc.success) { Write-Host '取不到账号' -ForegroundColor Red; exit 1 }
  $AccountId = $acc.result[0].id
}
$zones = Cf 'GET' "/zones?name=$Zone"
if (-not $zones.success -or -not $zones.result) { Write-Host "找不到 zone $Zone" -ForegroundColor Red; exit 1 }
$ZoneId = $zones.result[0].id

$dbs = Cf 'GET' "/accounts/$AccountId/d1/database"
$db = $dbs.result | Where-Object { $_.name -eq $DbName } | Select-Object -First 1
if (-not $db) { Write-Host "找不到 D1 库 $DbName，先跑 scripts/setup-d1.ps1" -ForegroundColor Red; exit 1 }
Write-Host ("账号={0}  zone={1}  D1={2}" -f $AccountId, $ZoneId, $db.uuid)

# --- 打包 ---
$bundle = Join-Path $env:TEMP 'resistance-worker.js'
node (Join-Path $PSScriptRoot 'build-api.mjs') $bundle
if ($LASTEXITCODE -ne 0) { Write-Host '打包失败' -ForegroundColor Red; exit 1 }
node --check $bundle
if ($LASTEXITCODE -ne 0) { Write-Host '打包产物语法错误' -ForegroundColor Red; exit 1 }

$meta = Join-Path $env:TEMP 'resistance-worker-meta.json'
$metaObj = @{
  main_module        = 'worker.js'
  compatibility_date = '2026-12-03'
  bindings           = @(@{ type = 'd1'; name = 'RESISTANCE_DB'; id = $db.uuid })
}
[System.IO.File]::WriteAllText($meta, ($metaObj | ConvertTo-Json -Depth 6 -Compress), (New-Object System.Text.UTF8Encoding($false)))

# --- 上传（multipart，模块 part 的 filename 必须等于 main_module）---
$resp = Join-Path $env:TEMP 'resistance-worker-resp.json'
$code = (curl.exe -sS -X PUT -H "Authorization: Bearer $Token" `
    -F "metadata=@$meta;type=application/json;filename=metadata.json" `
    -F "worker.js=@$bundle;type=application/javascript+module;filename=worker.js" `
    -o $resp -w '%{http_code}' `
    "$Api/accounts/$AccountId/workers/scripts/$WorkerName" 2>&1) -join ' '
Write-Host ("上传 http={0}" -f $code)
if ($code -ne '200') { Get-Content $resp -Raw; exit 1 }

# --- 路由 ---
if (-not $SkipRoutes) {
  $routes = Cf 'GET' "/zones/$ZoneId/workers/routes"
  $pats = @("$Zone/api/*", "www.$Zone/api/*")
  foreach ($p in $pats) {
    $exists = $routes.result | Where-Object { $_.pattern -eq $p }
    if ($exists) { Write-Host ("路由已存在：{0} -> {1}" -f $p, $exists.script); continue }
    $r = Cf 'POST' "/zones/$ZoneId/workers/routes" @{ pattern = $p; script = $WorkerName }
    if ($r -and $r.success) { Write-Host ("已建路由：{0}" -f $p) -ForegroundColor Green } else { Write-Host ("路由失败：{0}" -f $p) -ForegroundColor Red }
  }
}

Write-Host ''
Write-Host '=== 完成 ===' -ForegroundColor Cyan
Write-Host "验证： curl.exe -sS https://$Zone/api/resistance/health   # 期望 {`"ok`":true,`"db`":`"bound`"}"
