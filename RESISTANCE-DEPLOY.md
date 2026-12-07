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
