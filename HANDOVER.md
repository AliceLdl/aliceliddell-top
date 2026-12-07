# 交接文档：往 aliceliddell.top 上传 / 更新页面

> 面向：接手的其他代理（人也可以照着做）。
> 目标：任何静态页面 / 资源都能安全、可验证地发布到 `https://aliceliddell.top/<路径>`。
> 最后实测：2026-12-06（本次提交随文档一起推送）。

---

## 0. 一分钟版（TL;DR）

```powershell
$Site = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site'

# 1) 把页面放进站点目录（目录名就是 URL 路径）
#    例：新建 foo 页 -> $Site\foo\index.html  ->  https://aliceliddell.top/foo/

# 2) 提交
git -C $Site add -A
git -C $Site -c user.name='AliceLdl' -c user.email='alicelidel@foxmail.com' `
             commit -m '新增 /foo 页面'

# 3) 先对齐远端，再推送（远端名必须是 gh，不是 origin）
git -C $Site fetch gh main
git -C $Site push  gh HEAD:main

# 4) 等 20~60 秒 Cloudflare 自动构建（Workers Builds），然后校验字节一致
curl.exe -sS -L --compressed --max-time 120 -o "$env:TEMP\v.html" 'https://aliceliddell.top/foo/'
(Get-FileHash "$env:TEMP\v.html" -Algorithm MD5).Hash
(Get-FileHash "$Site\foo\index.html" -Algorithm MD5).Hash   # 两个必须相同
```

**三条铁律**

1. **不要用 `origin`**（`https://github.com/...`）推送 —— 这台机器上 `github.com:443` 的 TLS 会被拦，必定超时。用 `gh`（SSH over 443）。
2. **推送前先 `git fetch gh main`**；若远端有别人（或别的代理）用 API 推的提交，本地会分叉，按 §5.3 处理。
3. **没有字节级校验 = 没交付**。发布后必须比对线上与本地文件的 MD5/长度。

---

## 1. 硬事实（先记住这些，省掉 90% 的坑）

| 项目 | 值 |
|---|---|
| 线上地址 | `https://aliceliddell.top/`（Cloudflare **Workers + 静态资源**，自定义域 + AAAA `100::`） |
| GitHub 仓库 | `AliceLdl/aliceliddell-top`，分支 `main` |
| 本地站点目录 | `C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site` |
| 部署方式 | **push 到 main 即自动构建**（Workers Builds 的 GitHub 集成，构建配置在 Cloudflare 面板里，仓库里不要放 wrangler 配置），无需手动 upload，无需碰 DNS |
| 构建耗时 | 通常 20–60 s（改动大或文件多时更久） |
| 单文件上限 | **25 MiB**（Workers 静态资源限制，超过直接构建失败） |
| 文件数上限 | 20,000 个（当前约 1,200 个，注意别爆） |
| 可用推送通道 | ① `gh` 远端 = `ssh://git@ssh.github.com:443/AliceLdl/aliceliddell-top.git`（**首选**）② GitHub Git Data API（备选，见 §5.2） |
| 被墙通道 | `git push origin` / `git fetch origin`（HTTPS 到 github.com）—— 会超时，别浪费时间重试 |
| 提交身份 | `AliceLdl <alicelidel@foxmail.com>`（用 `-c` 临时指定，别去改全局配置） |

### 1.1 推送用的部署密钥（已配好，别提交进仓库）

- 私钥：`C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.gh-ssh-aliceliddell\id_ed25519`
- 公钥已作为**写权限 Deploy Key**（id `172116244`，标题 `dsh-push-2026`）加到仓库
- 仓库里已写死 `core.sshCommand`：

```powershell
git -C $Site config --get core.sshCommand
# ssh -i C:/Users/.../.gh-ssh-aliceliddell/id_ed25519 -p 443 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=C:/Users/.../.gh-ssh-aliceliddell/known_hosts
```

自检（应打印远端最新 commit 与 `refs/heads/main`，退出码 0）：

```powershell
git -C $Site ls-remote gh main
```

> 别用系统自带 `ssh -i ... -T git@ssh.github.com` 来自检：Windows 的 OpenSSH 会以「Bad permissions / UNPROTECTED PRIVATE KEY FILE」拒绝这把钥匙（而 git 用的是自带 OpenSSH，不检查这个），容易误判成钥匙失效。**以 git 命令为准。**

密钥丢了要重建（`gh` 已登录，token 里有 `repo` 权限）：

```powershell
$kd  = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.gh-ssh-aliceliddell'
New-Item -ItemType Directory -Force $kd | Out-Null
cmd /c "ssh-keygen -t ed25519 -f `"$kd\id_ed25519`" -N `"`" -C `"dsh-push@aliceliddell-top`" -q"
$tok  = (& 'C:\Program Files\GitHub CLI\gh.exe' auth token).Trim()
$body = @{ title='dsh-push'; key=(Get-Content "$kd\id_ed25519.pub" -Raw).Trim(); read_only=$false } | ConvertTo-Json -Compress
Invoke-RestMethod 'https://api.github.com/repos/AliceLdl/aliceliddell-top/keys' -Method Post `
  -Headers @{ Authorization="token $tok"; Accept='application/vnd.github+json'; 'User-Agent'='dsh' } `
  -Body $body -ContentType 'application/json'
```

重建后记得同步更新仓库里的 `core.sshCommand`（指向新的私钥路径）。

---

## 2. 目录 → URL 的映射规则

站点是纯静态托管，**目录结构就是 URL 结构**：

| 本地路径 | 线上 URL |
|---|---|
| `index.html` | `/` |
| `foo/index.html` | `/foo/`（`/foo/index.html` 会 307 跳到 `/foo/`，正常） |
| `foo/bar.css`、`foo/a.jpg` | `/foo/bar.css`、`/foo/a.jpg` |
| `404.html` | 任意 404 的兜底页 |
| `_headers` | **不发布为文件**，被 Cloudflare 当作响应头配置读取 |
| `.well-known/` | 原样发布（用于各种校验文件） |

约定：**一个页面 = 一个目录 + 目录里的 `index.html`**，附带资源放同目录下（相对路径引用），这样以后整体搬迁/删除都干净。

---

## 3. 标准上传流程（新增或更新一个页面）

### 3.1 放文件

```powershell
$Site = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site'
New-Item -ItemType Directory -Force "$Site\foo" | Out-Null
Copy-Item 'D:\某处\我的页面.html' "$Site\foo\index.html" -Force
```

注意：
- 单文件别超 25 MiB；超了就必须拆（参考 §7 的 /gacha 做法）。
- 页面里引用资源用**相对路径**（`av/x.jpg`、`./style.css`），不要写 `file:///` 或本地绝对路径。
- 检查换行：仓库 `.gitattributes` 是 `* text=auto eol=lf`，CRLF 文本会被规范化成 LF —— 不影响网页，但**校验 MD5 时要拿「提交后的内容」比对**（见 §5.4）。

### 3.2 提交

```powershell
git -C $Site add -A
git -C $Site -c user.name='AliceLdl' -c user.email='alicelidel@foxmail.com' commit -m '新增 /foo 页面'
git -C $Site log --oneline -3
```

### 3.3 推送（首选通道）

```powershell
git -C $Site fetch gh main        # 先看远端有没有新提交
git -C $Site push  gh HEAD:main   # 成功输出形如：abc1234..def5678  HEAD -> main
```

`push` 的进度信息走 stderr，PowerShell 会画成红色 `NativeCommandError` —— **不是失败**，看 `$LASTEXITCODE`（0 即成功）和末尾那行 `旧..新  HEAD -> main`。

若提示 non-fast-forward（说明远端领先）：

```powershell
git -C $Site fetch gh main
git -C $Site reset --soft FETCH_HEAD   # HEAD 挪到远端最新，工作区/暂存区保持你的内容
git -C $Site -c user.name='AliceLdl' -c user.email='alicelidel@foxmail.com' commit -m '你的提交信息'
git -C $Site push gh HEAD:main
```

### 3.4 等构建 + 校验

```powershell
# 轮询到线上长度变成新文件长度为止（构建中会先返回旧内容或 404）
for ($i=1; $i -le 15; $i++) {
  Start-Sleep -Seconds 20
  $o = "$env:TEMP\live.html"
  $s = (curl.exe -sS -L --compressed --max-time 90 -o $o -w '%{http_code}' 'https://aliceliddell.top/foo/' 2>&1) -join ' '
  $len = if (Test-Path $o) { (Get-Item $o).Length } else { 0 }
  "try$i $s bytes=$len"
  if ($len -eq (Get-Item "$Site\foo\index.html").Length) { break }
}

(Get-FileHash $o -Algorithm MD5).Hash
(Get-FileHash "$Site\foo\index.html" -Algorithm MD5).Hash   # 必须一致
```

MD5 不一致时按顺序查：① 是否还在构建（再等 30 s）② 是否被 Cloudflare 缓存（`curl` 加 `-H 'Cache-Control: no-cache'`，或换 `?v=$(Get-Random)`）③ 是否推错了分支/仓库。

---

## 4. 让资源带上正确缓存头（`_headers`）

站点根目录有 `_headers`（Workers 静态资源同样支持，语法：路径行 + 缩进的响应头）：

```
/gacha/av/*
  Cache-Control: public, max-age=31536000, immutable

/img/*
  Cache-Control: public, max-age=86400

/gacha/
  Cache-Control: public, max-age=0, must-revalidate
```

规则：
- **文件名带内容哈希**的资源（`av/<sha1_16>.jpg`）才用 `immutable` 长缓存；改名即换 URL，永不脏。
- **HTML 一律 `max-age=0, must-revalidate`**，否则用户看不到更新。
- 文件名固定但内容会变的资源（`/img/alice/*.png`）用中等时长（1 天），不要 `immutable`。

---

## 4.5 后端：独立 Worker + D1（现有例子 `/api/resistance`）

主站是**静态资源**，跑不了服务端逻辑。需要 API / 数据库时，本站的做法是**另起一个 Worker + zone 路由**，而不是往仓库塞 Pages 的 `functions/`：

| 组件 | 值 |
|---|---|
| API Worker | `aliceliddell-resistance-api`（脚本源码 `worker/api/resistance.js`） |
| 路由 | `aliceliddell.top/api/*`、`www.aliceliddell.top/api/*` → 该 Worker |
| D1 库 | `aliceliddell-resistance`，uuid `08adfac0-7460-4d49-94a7-3bb480753613`，绑定名 `RESISTANCE_DB` |
| 迁移 | `migrations/0001_resistance.sql` |
| 部署脚本 | `scripts/deploy-api.ps1`（幂等）；首次建库用 `scripts/setup-d1.ps1` |

```powershell
$env:CLOUDFLARE_API_TOKEN = '<token>'   # Workers:Edit、Workers Routes:Edit、D1:Edit、Account:Read
.\scripts\deploy-api.ps1                # 打包 worker/api/resistance.js → PUT 上传 → 确保路由
curl.exe -sS https://aliceliddell.top/api/resistance/health    # {"ok":true,"db":"bound"}
```

**别做**：
- 不要往仓库放 `functions/`（Pages 的机制）；实测会让 Workers 构建整体失败、站点停在旧版（`.gitignore` 已挡）。
- 不要提交 `wrangler.toml`/`wrangler.jsonc`：仓库里的 wrangler 配置会覆盖面板里的部署目标，可能把主站部署成另一个名字（`.gitignore` 已挡）。
- 往 D1 写中文时，`Invoke-RestMethod -Body <字符串>` 会按本地代码页编码存成 `3F 3F 3F`；**必须** `-Body ([Text.Encoding]::UTF8.GetBytes($json))`。
- multipart 上传 Worker 时，模块 part 的 `filename` 必须等于 metadata 的 `main_module`（都是 `worker.js`），否则报 `10021`。

细节见 `RESISTANCE-DEPLOY.md`。

---

## 5. 推送通道细节

### 5.1 SSH over 443（首选）

- 为什么用 443：`github.com:22` 与 `github.com:443` 都不通，但 **`ssh.github.com:443` 走的是 SSH 协议（不是 TLS）**，能通。
- 远端已配好：`git -C $Site remote -v` 应能看到 `gh  ssh://git@ssh.github.com:443/AliceLdl/aliceliddell-top.git`。
- 一次推送 20 MB 级别的大文件也能过（实测 23 MB 单文件）。

### 5.2 Git Data API（备选，SSH 不可用时）

`api.github.com` 是通的（只有 `github.com` 的 TLS 被拦）。手工造提交：

1. `GET /repos/AliceLdl/aliceliddell-top/git/ref/heads/main` → 远端 commit
2. `GET /repos/.../git/commits/<sha>` → `tree.sha`（base_tree）
3. 每个改动文件 `POST /repos/.../git/blobs`，body `{"content":"<base64>","encoding":"base64"}`
4. `POST /repos/.../git/trees`，body `{"base_tree":"<base>","tree":[{"path":"foo/index.html","mode":"100644","type":"blob","sha":"<blob>"}]}`
5. `POST /repos/.../git/commits`，body `{"message":"...","tree":"<新 tree>","parents":["<远端 commit>"]}`
6. `PATCH /repos/.../git/refs/heads/main`，body `{"sha":"<新 commit>","force":false}`

关键点：
- blob 内容要取 **git 里的版本**（`git cat-file blob HEAD:<path>`），不要直接读工作区文件 —— 文本文件被 `eol=lf` 规范化过，直接读会让 tree 哈希对不上。
- 造完 tree 后**必须**和本地 `git rev-parse 'HEAD^{tree}'` 比对，相同再提交 commit。
- 大文件（>5 MB）上传经常 400 / 连接中断，**重试 5~6 次**通常能过；实在不行换 SSH。

### 5.3 历史分叉

别人用 API 推的提交在本地不存在，本地 `git log` 会「看起来落后」。不要 `--force` 覆盖，按 §3.3 的 `reset --soft FETCH_HEAD` 把内容叠到远端最新之上。

### 5.4 校验 MD5 的正确姿势

- 二进制资源（jpg/png/woff2/mp4）：工作区文件与线上应完全一致。
- 文本（html/js/css/md）：仓库把它存成 LF。若工作区是 CRLF，请用 `git show HEAD:path`（或 `git cat-file blob`）导出再算 MD5。
- 线上是 gzip/brotli 传输，`curl --compressed` 会自动解压，`%{size_download}` 报的是**压缩后**字节数 —— 别拿它当文件长度，用落盘文件长度。

---

## 6. 大页面：拆资源 + 后台预取（以 `/gacha` 为例）

`/gacha` 原始是**单文件 23.4 MB**（1,127 张头像内联 base64），首屏要等整包下载。已改成「小 HTML + 独立头像 + 进入即后台预取」，脚本在：

- `C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.scripts\gacha-split.js`
  读 `gacha/index.html`，把每个 `m.av` 的 data URI 解码落盘为 `gacha/av/<sha1_16>.<ext>`（同内容自动去重），并把 JSON 里的值改成相对路径；顺带清空旧 `av/` 避免孤儿文件。
- `C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.scripts\gacha-lazy.js`
  在 `</body>` 前注入预取脚本（标记 `data-gggist-prefetch`）：进页面立刻以并发 4、间隔 40 ms 把全部头像灌进缓存，省流量模式/2G 自动跳过。

更新 `/gacha` 的固定流程（源文件是 `qq-members-export\out\GGGist档案馆_群友抽卡.html`，单文件带内联头像）：

```powershell
$Site = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\aliceliddell-top-site'
$Src  = 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\qq-members-export\out\GGGist档案馆_群友抽卡.html'
Copy-Item $Src "$Site\gacha\index.html" -Force
node 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.scripts\gacha-split.js' $Site
node 'C:\Users\HUAWEI\Documents\deepseek-harness\default-workspace\.scripts\gacha-lazy.js'  $Site
# 然后按 §3.2 / §3.3 提交推送；HTML 应约 23 万字节，av/ 约 1,066 个文件 / 17.4 MB
```

推广到别的大页面：**HTML 里超过 ~2 MB 的内联 base64 资源，一律拆成独立文件**（文件名用内容哈希），再用 `loading="lazy"` + 一个低并发预取脚本。

---

## 7. 常见故障速查

| 现象 | 原因 | 处理 |
|---|---|---|
| `git push origin` 卡住/超时、`Connection was reset` | `github.com` TLS 被拦 | 改用 `gh` 远端（§3.3） |
| `push` 输出红色 `NativeCommandError` | PowerShell 把 stderr 当错误 | 看 `$LASTEXITCODE` 与 `旧..新 HEAD -> main`，0 即成功 |
| 推上去后线上还是旧内容 | 构建未完成 / 浏览器或 CF 缓存 | 等 30–60 s；`curl` 加 `?v=随机数` 或 `Cache-Control: no-cache` |
| 线上 404，仓库里明明有 | 路径不是 `目录/index.html`，或构建失败 | 看 Cloudflare 面板里 Workers 的 Builds 日志；确认文件路径大小写 |
| 构建失败：文件过大 | 单文件 > 25 MiB | 拆分资源（§6） |
| API 造 tree 后哈希对不上 | 用了工作区内容而非 git 内容（CRLF 规范化） | 用 `git cat-file blob HEAD:<path>` 取字节（§5.2） |
| `Test-Path $x -and (...)` 报「找不到参数 and」 | PowerShell 把 `-and` 当参数 | 写成 `(Test-Path $x) -and (...)` |
| 变量莫名被覆盖 | PowerShell 变量名**大小写不敏感**（`$h` 与 `$H` 同一个） | 变量名带语义前缀，别只靠大小写区分 |
| `.NET` 读文件报路径不存在 | `[System.IO.File]` 的相对路径按**进程 CWD** 解析，不是 PS 当前位置 | 一律用绝对路径 |
| 页面里中文乱码 | 文件存成了 GBK | 以 UTF-8（无 BOM）保存，HTML 里 `<meta charset="utf-8">` |

---

## 8. 禁忌 / 注意

- **不要把私钥、token、`.env` 提交进仓库**。密钥放在仓库外的 `...\default-workspace\.gh-ssh-aliceliddell\`；`.gitignore` 已挡 `*.key`、`*.pem`、`.env*`。
- **不要改 DNS**：域名已接好 Workers 自定义域，日常只改内容。
- **不要 `git push --force`**：会把别人（或别的代理）的提交冲掉。
- **不要动 `president-sim/`（旧版）**：主页已不链接它，留着做历史；新版在 `president-sim-ai/`。
- **不要手改 `gacha/av/`**：文件名是内容哈希，改了就对不上；要换图请走 §6 的拆分脚本。
- 仓库里的大文件（`fmPf1KVp6/video.mp4` 20.5 MB、`gacha` 头像 17.4 MB）已接近单文件/总量边界，再加东西前先算一下体积。

---

## 9. 当前线上页面清单

| 路径 | 内容 | 本地位置 | 备注 |
|---|---|---|---|
| `/` | 主页（raincandy 主题 + Webcam 浮窗 + 三个小框入口） | `index.html` | 小框：电脑横排 / 手机竖排 |
| `/president-sim-ai/` | 总统模拟器 AI 版（单文件 ~3.9 MB） | `president-sim-ai/index.html` | 版本号在 `<title>` 与 `APP_VERSION` |
| `/president-sim/` | 总统模拟器旧版 | `president-sim/index.html` | 已不从主页链接 |
| `/mine-knight/` | 马步扫雷 | `mine-knight/index.html` | |
| `/gacha/` | GGGist 档案馆 · 抽卡 | `gacha/index.html` + `gacha/av/*` | 源文件在 `qq-members-export\out\`，见 §6 |
| `/fmPf1KVp6/` | 隐藏页（点「点我」播放） | `fmPf1KVp6/index.html` + `video.mp4` | 主页控制台彩蛋给出该路径 |

其他根文件：`404.html`（404 兜底）、`_headers`（缓存头）、`.gitattributes`（`eol=lf`）、`DEPLOY.md`（建站历史手册，非日常流程）、`HANDOVER.md`（本文）。

---

## 10. 交付前自检清单

- [ ] 文件在正确目录，路径即 URL（`目录/index.html`）
- [ ] 单文件 < 25 MiB；大资源已拆分
- [ ] 页面内引用是相对路径，无本地绝对路径 / `file://`
- [ ] `git status` 只包含本次该动的文件（别把临时文件、密钥带进去）
- [ ] 提交信息说清改了什么
- [ ] `git fetch gh main` 后 `git push gh HEAD:main` 成功（`$LASTEXITCODE = 0`）
- [ ] 线上返回 200，长度与 MD5 与本地一致
- [ ] 需要新缓存头的资源，`_headers` 已加规则并验证响应头
- [ ] 工作区 `git status` 干净
