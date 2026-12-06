# Autopilot Remote — autopilot 手机应用

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [**简体中文**](README.zh-CN.md) | [한국어](README.ko.md)

在手机上查看 [autopilot](../README.md) 正在做什么并进行控制：当前步骤、完成度、截止时间、订阅额度、等待你处理的事项、完整日志，还可以**向 Claude 发送指令**或**停止运行**。

- **Android 应用**（APK 见 [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)）或**任何手机浏览器**（可添加到主屏幕；在 iPhone 上主屏幕图标有独立存储，需把配对链接粘贴进去一次）。
- **无云端、无账号：** 你电脑上的一个小服务器（Python 3.9+，仅标准库）提供应用，并且只响应已配对的手机。
- **离线感知：** 无法连接电脑时，应用保留最后的数据，显示最后更新时间，并以逐渐拉长的间隔重试（“重试”按钮立即重试）；发送的消息在 Claude 收到前显示“排队中”，之后显示“已送达”。
- 电脑的每个回复也带签名；验证失败的回复不会显示（“回复不可信”）。
- 界面支持 **13 种语言**，浅色与深色主题。

## 安装

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

然后在运行 autopilot 的项目中对 Claude 说 **“start the autopilot phone app”**（或运行 `/autopilot-remote:start`）。Claude 会在后台启动服务器。

不使用 Claude Code 插件时：`python3 remote/server/autopilot_remote.py --project /path/to/project`（Windows：`py remote\server\autopilot_remote.py --project C:\path\to\project`）。

## 配对手机

1. 服务器会自动在电脑的浏览器中打开**配对页面**。它是一个私有的本地文件 `<config>/autopilot-remote/pair.html`，不是网址：服务器没有配对 URL。使用 `--no-browser` 可跳过打开。只用 `--local` 而不带 `--host` 时，二维码指向 127.0.0.1，所以若要手机扫描，请设置 `--host`。
2. 用手机相机扫描第一个**浏览器**二维码，并在浏览器中打开链接（不要搜索）；可用 *添加到主屏幕* 获得图标。**Android 应用**二维码折叠在“我已安装 Android 应用”下：需先安装 APK（Releases 页面 → `autopilot-remote-<version>.apk`），否则会打开网页搜索。
3. 手机和电脑必须在同一网络。在 Windows 上，系统询问时请允许 Python 通过**专用网络**的防火墙。

要解除所有手机的配对，请停止服务器，再用 `--new-token` 重新启动。

## 你可以做什么

| 在手机上 | 在电脑上发生什么 |
|---|---|
| 查看状态 | 读取 `.claude/autopilot/on` 和 `log.md`；额度来自 `~/.claude/autopilot-usage`，对照 `autopilot.conf` 中的 `five_hour_limit` / `weekly_limit` |
| 发送指令 | 写入一个文件 `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg`（在项目之外，原子写入；未送达的最多 20 条，每条最多 2000 个字符）。在所属会话下一次停止时，其 Stop hook 会按顺序、完整地把它们作为你的消息交给 Claude，把它们改名为 `.sent`，并在它们所启动的那一轮的下一次停止时删除（如果该原因丢失，则在送达后一天内，新的一轮会再次收到它们，并标注“重新发送”）。 |
| 停止 | 写入 `.claude/autopilot/stop`（与 autopilot 面板的 Stop 使用同一个文件）。Claude 会完成当前步骤、提交并总结。 |
| 暂停 / 继续 | 写入或删除 `.claude/autopilot/paused-user`。Claude 完成当前步骤后等待；继续会删除该文件。如果 Claude 已经空闲，请在电脑上输入任意消息。 |
| 打开日志 | 显示 `log.md`（最多最后 64 KB） |

如需与**不在** autopilot 下的会话交流，请使用官方 Claude 应用中的 Remote Control。Autopilot Remote 是它的补充：一目了然的仪表盘，并且手机上无需 Claude 账号。

## 在外网使用

服务器在局域网内使用明文 HTTP。要从任何地方访问，请让两台设备都加入 [Tailscale](https://tailscale.com)（个人使用免费，端到端加密）：

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` 只监听本机（Tailscale serve 会转发到它）。`--host` 会被记住，并把该地址写入配对二维码。**不要**通过端口转发把服务器暴露到公网；如果使用隧道（例如 Cloudflare Tunnel），请同时用隧道自带的访问控制保护它。

## 在电脑关机时将其开机(可选,vobank-wake)

关机的电脑无法回应手机。[vobank-wake](https://github.com/Vobank/vobank-wake)(`/plugin install wake@vobank`)是一个独立程序:家里一台始终开机的小帮手(Raspberry Pi、旧 Android 手机、NAS)发送 Wake-on-LAN 数据包。在 Android 应用中打开它的配对链接(`vobank-wake://pair?...`,它会打印二维码),“无法连接到你的电脑”界面就会多出一个 **开启电脑** 按钮,它会打开中继自己的页面,由该页面发出签名请求;**忘记唤醒中继** 可再次移除。PWA 只做提示(PWA 由电脑提供);不使用时一切照旧。保存了中继后,电脑无响应时主页上出现的横幅还会显示 **电脑已关机?开机**,点它打开该界面。家里没有常开设备?vobank-wake 的签到模式(电脑睡眠而不是关机)不需要它;它自己的手机按钮由 `checkin enable` 给出。

## 服务器选项

| 选项 | 含义 |
|---|---|
| `--project DIR` | 要监视的项目；可重复多次。**替换** `~/.claude/autopilot-remote.json` 中记住的列表。默认：记住的列表，否则当前文件夹 |
| `--add-project DIR` | 把项目添加到记住的列表，保留其他项目（start skill 使用它） |
| `--port N` | 端口（默认 8787，会被记住） |
| `--local` | 只监听 127.0.0.1（配合 Tailscale serve 或隧道；会被记住）；没有 `--host` 时二维码指向 127.0.0.1 |
| `--lan` | 重新监听局域网（撤销已记住的 `--local`） |
| `--stop` | 停止本机上运行的服务器；再次启动以添加项目 |
| `--host NAME` | 配对链接使用的地址：名称/IP，或完整 origin，例如 `https://pc.tailnet.ts.net`（会被记住） |
| `--new-token` | 签发新令牌；所有已配对手机都必须重新配对 |
| `--no-browser` | 不自动打开配对页面（文件仍会写入） |
| `--autostart on\|off\|status` | 登录时启动服务器，只要电脑开着，手机页面就能使用（`on`，无需管理员权限）；`off` 取消，`status` 查看。需要先在项目中启动过一次（`/autopilot-remote:start`） |

## 安全

- **令牌从不经过网络传输。** 随机的 256 位令牌（`~/.claude/autopilot-remote.json`，权限 600）只通过配对二维码共享一次（放在 URL 片段中，浏览器从不发送或记录）。此后每个 API 调用都会签名：请求头 `X-AR-Time`、`X-AR-Nonce` 和 `X-AR-Sig`（HMAC-SHA256）。请求在签名后 120 秒内有效，每个 nonce 只被接受一次，因此在 Wi-Fi 上监听的人只能看到签名而看不到令牌，也无法重放或篡改请求。
- **未加密，请注意。** 状态、日志文本和你的指令在局域网中以明文 HTTP 传输，可能被嗅探 Wi-Fi 的人读取。在不信任的网络上请使用 Tailscale（加密）。
- **在你无法控制的网络上，请使用 Android 应用而不是浏览器。** Android 应用自带网页应用副本，并把令牌保存在私有存储中；浏览器/主屏幕版本从电脑地址加载代码，并把令牌保存在该地址的浏览器存储中：如果手机之后加入另一个网络，同一地址上由别的机器应答（例如酒店 Wi-Fi），或有人伪造你的电脑，那台机器就能提供自己的页面并读取令牌。离家使用浏览器版本时，请通过 `tailscale serve` 使用 HTTPS；在不受信任的网络上，如有疑虑请用 `--new-token` 撤销。
- **没有配对端点。** 服务器把 `<config>/autopilot-remote/pair.html` 写成私有本地文件并打开；`/pair` 和 `/pair/info` 不存在，因此反向代理或隧道无法泄露令牌。
- **限流：** 只统计签名失败的请求（每个地址 10 分钟 20 次）；有效签名永远不会被锁定。最多 32 个连接（每个地址 8 个），请求体最大 16 KB。
- **指令存放在项目之外：** `<config>/autopilot-remote/inbox/<session id>/*.msg`，每条消息一个文件，原子写入；未送达的最多 20 条，每条 2000 个字符。项目内的任何内容都不会被当作手机消息，因此克隆来的仓库无法植入消息。
- **写入范围很窄：** 服务器只写这些消息文件和 `stop`, `paused-user`（仅在你列出的项目中、且仅在 autopilot 运行时）。它从不运行命令，也从不读取其他文件。
- **指令是被设计为受信任的输入：** 持有令牌的人可以像在聊天中键入一样指挥 Claude。请像对待密码一样对待配对页面和 `~/.claude/autopilot-remote.json`；`--new-token` 会撤销所有手机。

完整文档：[README.md（英文）](README.md)

**会话视图**:项目卡片中的只读“会话(实时)”区(`GET /api/session`,每 3 秒刷新)显示终端里 Claude 在做什么:你的提示、Claude 的回复,以及每次工具调用一行(名称和描述)。刻意不显示命令输出、文件内容和工具输入,因为机密常在其中;明显的密钥会被遮盖。尽力而为:Claude 自己的回复可能引用文件内容。 积压很多时(新条目超过 400 条),服务器只返回最新的 400 条,不再分页,页面会显示一行“(更早的条目已跳过)”。
