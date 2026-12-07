# setup-d1.ps1 —— 一条命令配好 /resistance 的 D1（建库 + 迁移 + Pages 绑定 + 回写 wrangler.toml + 推送）
#
# 用法（PowerShell）：
#   $env:CLOUDFLARE_API_TOKEN = '<你的 token>'   # 权限：D1:Edit、Pages:Edit、Account:Read
#   .\scripts\setup-d1.ps1                       # 只做 D1 + 绑定（functions 保持移除状态）
#   .\scripts\setup-d1.ps1 -WithFunctions        # 额外把 functions/ 恢复回来并推送
#   .\scripts\setup-d1.ps1 -Logs                 # 只打印最近一次 Pages 构建日志
#
# 参数：
#   -AccountId <hex32>  账号 ID（默认取第一个账号）
#   -Project   <name>   Pages 项目名（默认按域名 aliceliddell.top 自动识别）
#   -DbName    <name>   D1 库名，默认 aliceliddell-resistance
#   -SkipPush           只配置，不 commit/push
#
# 注意：Cloudflare Pages 的 Functions 通过 env.RESISTANCE_DB 取绑定，
#       binding 名必须与 functions/api/resistance.js 里用的一致。

[CmdletBinding()]
param(
  [string]$AccountId,
  [string]$Project,
  [string]$DbName = 'aliceliddell-resistance',
  [switch]$WithFunctions,
  [switch]$Logs,
  [switch]$SkipPush
)

$ErrorActionPreference = 'Continue'
$Site = Split-Path -Parent $PSScriptRoot
$Token = $env:CLOUDFLARE_API_TOKEN
if (-not $Token) { Write-Host '缺少 CLOUDFLARE_API_TOKEN 环境变量' -ForegroundColor Red; exit 1 }

$Api = 'https://api.cloudflare.com/client/v4'
$H = @{ Authorization = "Bearer $Token"; 'Content-Type' = 'application/json' }

function Cf([string]$Method, [string]$Path, $Body) {
  $uri = "$Api$Path"
  try {
    if ($null -ne $Body) {
      $json = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 12 -Compress }
      return Invoke-RestMethod -Method $Method -Uri $uri -Headers $H -Body $json -TimeoutSec 120
    }
    return Invoke-RestMethod -Method $Method -Uri $uri -Headers $H -TimeoutSec 120
  } catch {
    $detail = ''
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail = $_.ErrorDetails.Message }
    Write-Host ("API 失败 {0} {1} -> {2} {3}" -f $Method, $Path, $_.Exception.Message, $detail) -ForegroundColor Red
    return $null
  }
}

$verify = Cf 'GET' '/user/tokens/verify'
if (-not $verify -or -not $verify.success) { Write-Host 'token 无效或权限不足' -ForegroundColor Red; exit 1 }
Write-Host 'token 有效' -ForegroundColor Green

if (-not $AccountId) {
  $accounts = Cf 'GET' '/accounts'
  if (-not $accounts.success -or -not $accounts.result) { Write-Host '取不到账号列表（token 可能缺 Account:Read）' -ForegroundColor Red; exit 1 }
  $AccountId = $accounts.result[0].id
  Write-Host ("账号：{0} ({1})" -f $accounts.result[0].name, $AccountId)
}

if (-not $Project) {
  $projs = Cf 'GET' "/accounts/$AccountId/pages/projects"
  if ($projs.success -and $projs.result) {
    $hit = $projs.result | Where-Object { ($_.domains -contains 'aliceliddell.top') } | Select-Object -First 1
    if (-not $hit) { $hit = $projs.result | Select-Object -First 1 }
    $Project = $hit.name
  }
}
Write-Host ("Pages 项目：{0}" -f $Project)

# --- 只打印构建日志 ---
if ($Logs) {
  $deps = Cf 'GET' "/accounts/$AccountId/pages/projects/$Project/deployments"
  if (-not $deps.success -or -not $deps.result) { Write-Host '取不到部署列表' -ForegroundColor Red; exit 1 }
  $latest = $deps.result[0]
  Write-Host ("最新部署：{0}  环境={1}  创建={2}  stage={3}" -f $latest.id, $latest.environment, $latest.created_on, $latest.latest_stage.name)
  $log = Cf 'GET' "/accounts/$AccountId/pages/projects/$Project/deployments/$($latest.id)/history/logs"
  if ($log -and $log.result) {
    foreach ($d in $log.result.data) {
      Write-Host ("--- [{0}] {1} ---" -f $d.line_count, $d.stage)
      Write-Host $d.logs
    }
  } else { Write-Host '没有日志内容' -ForegroundColor Yellow }
  exit 0
}

# --- D1：有就复用，没有就建 ---
$dbs = Cf 'GET' "/accounts/$AccountId/d1/database"
$db = $null
if ($dbs -and $dbs.result) { $db = $dbs.result | Where-Object { $_.name -eq $DbName } | Select-Object -First 1 }
if ($db) {
  Write-Host ("复用已有 D1：{0}  uuid={1}" -f $db.name, $db.uuid) -ForegroundColor Yellow
} else {
  $created = Cf 'POST' "/accounts/$AccountId/d1/database" @{ name = $DbName }
  if (-not $created -or -not $created.success) { Write-Host '建库失败' -ForegroundColor Red; exit 1 }
  $db = $created.result
  Write-Host ("已创建 D1：{0}  uuid={1}" -f $db.name, $db.uuid) -ForegroundColor Green
}
$DbId = $db.uuid

# --- 迁移：逐条执行 ---
$sqlFile = Join-Path $Site 'migrations\0001_resistance.sql'
if (-not (Test-Path $sqlFile)) { Write-Host "找不到 $sqlFile" -ForegroundColor Red; exit 1 }
$sql = Get-Content $sqlFile -Raw -Encoding UTF8
$statements = @()
foreach ($chunk in ($sql -split ';')) { $s = $chunk.Trim(); if ($s) { $statements += $s } }
Write-Host ("迁移语句数：{0}" -f $statements.Count)
$failed = 0
foreach ($stmt in $statements) {
  $r = Cf 'POST' "/accounts/$AccountId/d1/database/$DbId/query" @{ sql = $stmt }
  if (-not $r -or -not $r.success) { $failed++; Write-Host ("  失败：{0}" -f $stmt.Substring(0, [Math]::Min(70, $stmt.Length))) -ForegroundColor Red }
}
if ($failed -gt 0) { Write-Host "迁移有 $failed 条失败" -ForegroundColor Red; exit 1 }
Write-Host '迁移完成' -ForegroundColor Green

# --- Pages 绑定（production + preview） ---
$bind = @{ d1_databases = @(@{ name = 'RESISTANCE_DB'; id = $DbId }) }
$patch = Cf 'PATCH' "/accounts/$AccountId/pages/projects/$Project" @{ deployment_configs = @{ production = $bind; preview = $bind } }
if (-not $patch -or -not $patch.success) { Write-Host '绑定失败（token 可能缺 Pages:Edit）' -ForegroundColor Red; exit 1 }
Write-Host 'Pages 绑定已写入（RESISTANCE_DB）' -ForegroundColor Green

# --- 回写 wrangler.toml ---
$tomlPath = Join-Path $Site 'wrangler.toml'
if (Test-Path $tomlPath) {
  $t = Get-Content $tomlPath -Raw -Encoding UTF8
  $t = [regex]::Replace($t, 'database_id\s*=\s*"[^"]*"', ('database_id = "' + $DbId + '"'))
  [System.IO.File]::WriteAllText($tomlPath, $t, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host 'wrangler.toml 已写入 database_id' -ForegroundColor Green
}

# --- 可选：恢复 functions/ ---
if ($WithFunctions) {
  $stash = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.stash-functions'
  if ((Test-Path $stash) -and -not (Test-Path (Join-Path $Site 'functions'))) {
    Copy-Item "$stash\*" (Join-Path $Site 'functions') -Recurse -Force
    Write-Host 'functions/ 已从暂存区恢复' -ForegroundColor Yellow
  }
}

# --- 提交推送 ---
if (-not $SkipPush) {
  git -C $Site add -A wrangler.toml functions
  git -C $Site -c user.name='AliceLdl' -c user.email='alicelidel@foxmail.com' commit -m "配置 D1：绑定 RESISTANCE_DB（$DbName）" 2>&1 | Select-Object -Last 2
  git -C $Site fetch gh main 2>&1 | Out-Null
  git -C $Site push gh HEAD:main 2>&1 | Select-Object -Last 2
  Write-Host ('push exit=' + $LASTEXITCODE)
}

Write-Host ''
Write-Host '=== 完成 ===' -ForegroundColor Cyan
Write-Host ("D1 库：{0}" -f $DbName)
Write-Host ("database_id：{0}" -f $DbId)
Write-Host '验证：'
Write-Host '  curl.exe -sS https://aliceliddell.top/api/resistance'
Write-Host '  期望 {"records":[...],"recent":[...]}，不再是 503 纪录库尚未配置'
