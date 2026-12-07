# 电阻挑战部署说明

页面标题和交互：深色图表风格；首页新增“电阻连续覆盖”入口。挑战范围为 k=4..15，每个 k 初始基准 2^k−1，标注 ¥5。提交者填署名和阻值表，并选择自动枚举或见证验证；见证可粘贴或上传 .txt 文件。

页面路径：`/resistance/`；API：`/api/resistance`（Cloudflare Pages Functions）；数据存储：Cloudflare D1。

## 建库与绑定

1. 在 Cloudflare Dashboard 的 D1 页面创建数据库 `aliceliddell-resistance`。
2. 把数据库 ID 填入 `wrangler.toml` 的 `database_id`。
3. 在 Pages 项目设置中为 Production 与 Preview 环境创建 D1 binding，变量名为 `RESISTANCE_DB`，绑定到该数据库。
4. 从站点根目录执行数据库迁移：

   ```sh
   npx wrangler d1 migrations apply aliceliddell-resistance --remote
   ```

5. 部署 Pages 项目。静态页面可直接放在 `resistance/index.html`；`functions/api/resistance.js` 会提供 API 路由。

## 验证模式

- **自动枚举**：服务器用 BigInt 有理数精确枚举每个非空子集的所有串并联拓扑，求精确连续覆盖上限。超出计算预算的提交不保存。
- **提交见证**：服务器只解析并核验上传/粘贴的逐整数表达式，不运行全量枚举。见证必须覆盖每个整数 `1..N`；每个电阻编号在一条表达式内最多出现一次。该记录只证明覆盖下界，不说明 `N+1` 不可实现。
- 所有 k 的起始基准为 `2^k−1`，挑战范围为 `k=4..15`，每个 k 标注 ¥5 悬赏。

## 本地状态

仓库初始状态没有 D1 数据库 ID 或 Pages binding。完成以上 Cloudflare 配置前，页面会显示静态基准，API 返回“纪录库尚未配置”。

---

## 当前进度（2026-12-07 实测）

| 项 | 状态 |
|---|---|
| `/resistance/` 静态页 | ✅ 已上线（`d63eddc` 的页面部分；首页第 4 个小框入口已生效） |
| `/api/resistance`（Pages Function） | ⛔ 未上线：`functions/` 一进仓库，Pages 构建就失败（页面停留旧版、新路径 404） |
| D1 数据库 | ⛔ 未创建（缺 Cloudflare API Token） |
| `wrangler.toml` | 本地已有，`database_id` 仍是占位符，**故意未提交**（避免构建期校验失败） |
| `migrations/0001_resistance.sql` | ✅ 已在仓库，等库建好后执行 |
| 一键脚本 | ✅ `scripts/setup-d1.ps1`（建库 + 迁移 + 绑定 + 回写 + 推送，`-Logs` 可拉构建日志） |

### 为什么 `functions/` 会让构建失败

实测对比：
- 带 `functions/api/resistance.js` 推送（`d63eddc`）→ 11 分钟仍无新部署，`/resistance/` 与 `/api/resistance` 都是 404，首页停在旧版 3 个入口；
- 把 `functions/` 移出仓库后再推（`7cf8b6c`）→ **25 秒内**部署完成，`/resistance/` 200、首页 4 个入口。

也就是说：**Pages 项目当前不接受 Functions 目录**（很可能是项目为 Direct Upload 类型，或构建配置里没有启用 Functions）。确认与修复需要 API Token 拉构建日志：

```powershell
$env:CLOUDFLARE_API_TOKEN = '<token>'
.\scripts\setup-d1.ps1 -Logs
```

`functions/api/resistance.js` 已暂存在仓库外：
`C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.stash-functions\api\resistance.js`

### 一条命令完成剩余工作

```powershell
$env:CLOUDFLARE_API_TOKEN = '<token>'      # 权限：D1:Edit、Pages:Edit、Account:Read
cd C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site
.\scripts\setup-d1.ps1                     # 建库 + 迁移 + 绑定 + 写 database_id + 推送
```

脚本会：复用或创建 D1 `aliceliddell-resistance` → 逐条执行 `migrations/0001_resistance.sql` → 给 Pages 项目的 production/preview 都加上 `RESISTANCE_DB` 绑定 → 把真实 `database_id` 写回 `wrangler.toml` → 提交推送。

Functions 的上线要等构建问题定位后，再跑 `.\scripts\setup-d1.ps1 -WithFunctions` 把 `functions/` 恢复并推送。

