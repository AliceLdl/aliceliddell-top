# 电阻挑战部署说明

页面标题和交互：深色图表风格；首页新增「电阻连续覆盖」入口。挑战范围为 k=4..15，每个 k 初始基准 2^k−1，标注 ¥5。提交者填署名和阻值表，并选择自动枚举或见证验证；见证可粘贴或上传 .txt 文件。

- 页面路径：`/resistance/`
- API：`https://aliceliddell.top/api/resistance`（GET 读纪录，POST 提交）
- 存储：Cloudflare D1 `aliceliddell-resistance`

## 实际架构（2026-12-07 实测，和最初设想不同）

站点**不是** Cloudflare Pages，而是 **Workers + 静态资源**（自定义域 `aliceliddell.top` 通过 AAAA `100::` + Worker Custom Domain 生效）：

| 组件 | 实际形态 |
|---|---|
| 主站 | Worker `aliceliddell-top`，仓库根目录作为静态资源发布（push 到 `main` 自动构建，约 25–60 秒） |
| 后端 API | 独立 Worker `aliceliddell-resistance-api`，绑定 D1 `RESISTANCE_DB` |
| 路由 | `aliceliddell.top/api/*` 与 `www.aliceliddell.top/api/*` → API Worker（比主站的 Custom Domain 优先匹配） |
| 数据库 | D1 `aliceliddell-resistance`，uuid `08adfac0-7460-4d49-94a7-3bb480753613` |

### 为什么不用 Pages Functions

把 `functions/api/resistance.js` 放进仓库推送后：**11 分钟没有任何新部署**，`/resistance/` 和 `/api/resistance` 都是 404，首页停在旧版。把 `functions/` 移出仓库再推，**25 秒内**部署完成。原因是 Pages Functions 属于 Pages 的机制，而本站在 Workers 上，`functions/` 只会干扰构建。因此后端改成「独立 Worker + 路由」，源码放 `worker/api/resistance.js`。

## 目录约定

```
resistance/index.html        页面（静态资源，随主站构建发布）
worker/api/resistance.js     API 源码（Pages 风格的 onRequestGet / onRequestPost）
scripts/build-api.mjs        打包：改写 export、拼上 Worker fetch 入口，输出单文件
scripts/deploy-api.ps1       部署：打包 → PUT 上传 Worker（带 D1 绑定）→ 确保 zone 路由
scripts/setup-d1.ps1         建库 → 迁移 → 回写 database_id → 推送（首次用）
migrations/0001_resistance.sql  建表 + 12 条 2^k−1 基准
wrangler.toml                仅本地参考用，**已 gitignore**（避免干扰主站构建）
```

## 更新 API

```powershell
$env:CLOUDFLARE_API_TOKEN = '<token>'    # Workers:Edit、Workers Routes:Edit、D1:Edit、Account:Read
cd C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site
.\scripts\deploy-api.ps1                 # 幂等：重复跑只会更新脚本，不会重复建路由
```

注意：multipart 上传时模块 part 的 `filename` **必须**等于 metadata 里的 `main_module`（都是 `worker.js`），否则报 `10021 Main module name is not present in bundle`。

## 数据库操作（D1 HTTP API）

```powershell
$tok = $env:CLOUDFLARE_API_TOKEN
$acct = '0444e05c2e9110e6f6540666296de9a1'
$db   = '08adfac0-7460-4d49-94a7-3bb480753613'
$sql  = 'SELECT k, best, author FROM resistance_records ORDER BY k'
$json = @{ sql = $sql } | ConvertTo-Json -Compress
$bytes = [System.Text.Encoding]::UTF8.GetBytes($json)      # 必须发 UTF-8 字节
Invoke-RestMethod "https://api.cloudflare.com/client/v4/accounts/$acct/d1/database/$db/query" `
  -Method Post -Headers @{ Authorization = "Bearer $tok"; 'Content-Type' = 'application/json; charset=utf-8' } `
  -Body $bytes
```

⚠️ 用 `Invoke-RestMethod -Body <字符串>` 发中文会被按本地代码页编码，D1 里存成 `3F 3F 3F`（问号）。**一律先 `[System.Text.Encoding]::UTF8.GetBytes($json)` 再发**。

## 当前限制（2026-12-07）

| 项 | 值 | 位置 |
|---|---|---|
| 请求体上限 | **100,000,000 B（100 MB）**，超出返回 413 | `worker/api/resistance.js` `MAX_BODY` |
| 见证文本长度 | `MAX_BODY - 4000` | 同上 |
| 见证行数 | **无上限**（曾经卡 10 万行，已去掉，只校验非空） | `parseWitnesses` |
| 单行格式 | `整数 = 表达式`，目标整数 ≤ 100 位 | 同上 |
| 单个阻值 | 正有理数，分子/分母各 ≤ 100 位 | `parseResistors` |
| 自动枚举预算 | `MAX_DP_VALUES = 1,250,000`、`MAX_DP_PAIRS = 4,000,000` | `exactCover` |

平台侧天花板：Workers 单次 **内存 128 MB**、**CPU 时间**按套餐。100 MB 的 JSON 解析会把 100 MB 读成约 200 MB 的 UTF-16 字符串，很可能先撞内存墙（报 `1102 exceeded memory`）。实测 18 MB 请求正常（能进到解析阶段），再大需要实测权衡。

## 验证模式

- **自动枚举**：服务器用 BigInt 有理数精确枚举每个非空子集的所有串并联拓扑，求精确连续覆盖上限。超出计算预算的提交不保存。
- **提交见证**：服务器只解析并核验上传/粘贴的逐整数表达式，不运行全量枚举。见证必须覆盖每个整数 `1..N`；每个电阻编号在一条表达式内最多出现一次。该记录只证明覆盖下界，不说明 `N+1` 不可实现。
- 所有 k 的起始基准为 `2^k−1`，挑战范围为 `k=4..15`，每个 k 标注 ¥5 悬赏。

## 上线检查清单

```powershell
curl.exe -sS https://aliceliddell.top/api/resistance/health     # {"ok":true,"db":"bound"}
curl.exe -sS https://aliceliddell.top/api/resistance            # {"records":[12 条],"recent":[...]}
curl.exe -sS -o NUL -w '%{http_code}' https://aliceliddell.top/resistance/   # 200
```

POST 自测（k=4 的 1,2,4,8 恰好覆盖 1..15，等于基准，不会刷纪录）：

```json
{"k":4,"author":"自测","resistors":"1,2,4,8","mode":"auto"}
```

## 历史遗留

- `functions/api/resistance.js` 已从仓库移除（原因见上）。原始文件另存在
  `C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.stash-functions\api\resistance.js`，
  现行版本在 `worker/api/resistance.js`。
- `wrangler.toml` 里的 `database_id` 已填真实值，但**不要提交**（`.gitignore` 已挡）。
