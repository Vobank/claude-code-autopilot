# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [**简体中文**](README.zh-CN.md) | [한국어](README.ko.md)

**网站:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/zh-CN/index.html) — Vobank 全部 Claude Code 插件一览

**让 Claude Code 变成一支资深工程团队,一直工作到你把它关掉。** Autopilot 在写代码之前先规划架构,以经过验证的垂直切片逐步构建,在每次改动时运行你的质量门禁(quality gates),请独立的评审者对成果挑刺,并持续工作数小时,而不是二十分钟后就喊“完成!”。

> 下文用到两个术语。**Bar** = “完成”的定义:针对你的项目写出的一份可检查的标准清单。**Stop hook** = Claude Code 的一种 hook,在 Claude 试图结束本轮时运行;autopilot 用它把 Claude 送回去继续工作。

## 运行之前

- **Git 安全。** Autopilot 会创建并切换到新分支 `autopilot/YYYYMMDD-HHMM`,把你对*已跟踪*文件的未提交改动以“State before autopilot”提交到该分支,并打上标签 `autopilot-start-YYYYMMDD-HHMM`;你自己的分支保持不变。之后的一切都只是本地提交,绝不 push。说 `roll everything back` 即可回到该标签。 若没有仓库,它会在本地执行 `git init`(绝不在主目录或文件系统根目录),在没有 `.gitignore` 时创建一个,并把项目文件作为起点提交(密钥保持未跟踪);没有 git 就没有回滚点。`.claude/autopilot/`(其状态)会被加入 `.git/info/exclude`。
- **它会修改的设置。** `~/.claude/settings.json`:设置 `statusLine`(已有的会被保存并继续显示);其状态栏脚本会被复制到 `~/.claude/hooks/`。项目的 `.claude/settings.local.json`:把 `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` 设为 `"1000"`(仅限该项目),并且在项目的共享设置定义了自己的 `statusLine` 时,也会设置 `statusLine`。Claude Code 可能会请求你的许可。项目共享的 `.claude/settings.json` 绝不会被修改。完整清单与卸载方式见 [README.md](docs/guide.md#uninstall)。
- **首次运行。** 该上限设置只对新会话生效,所以第一次运行可能在大约 8 轮后停止:输入 `claude --continue` 即可继续。

## 安装

在 Claude Code 中:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

在 shell 中: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**从 2.2.x 或更早版本升级：** 在以前用过的项目中，第一次 `enable autopilot` 会被拒绝一次：autopilot 只继续它在这台电脑上启动时自己记录的状态。它会把旧的 `.claude/autopilot` 文件原样（不读取）移到 `~/.claude/autopilot-untrusted/`，并显示一条把它们放回原处的命令。运行该命令（若想从头开始则不运行），然后再说一次 `enable autopilot`。

### 试一试

在 Claude Code 中打开任意项目并输入:

```
enable autopilot for 1 hour
```

它会在一小时后自行停止;想提前结束,说 `turn off autopilot`(单独说 `stop` 只会暂停)。

可选:`/plugin install autopilot-panel@vobank` 会在聊天旁添加实时面板(见 [panel/README.md](panel/README.md));`/plugin install autopilot-remote@vobank` 会添加一个本地小型服务器和应用,用手机查看并控制运行(见 [remote/README.md](remote/README.md))。

**环境要求:**Claude Code;bash(macOS/Linux 自带,Windows 需安装 [Git for Windows](https://git-scm.com/download/win));git 为可选(用作回滚点)。额度规则需要 claude.ai Pro/Max 登录,只有这样 Claude Code 才会报告额度用量。 macOS：从 2.2.0 版本起支持（/bin/bash 3.2，[#2](https://github.com/Vobank/claude-code-autopilot/issues/2)）。

## 使用方法

| 说 | 效果 |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | 启动。如果已有日志,则从上次中断处继续 |
| `autopilot for 3 hours` · `autopilot until 8 am` | 带截止时间启动;到点由 hook 关闭 |
| Esc → `how much is left?` · `/autopilot:status` | 完成度(%)、剩余时间(区间)、主要剩余部分、等你处理的事项、额度。工作继续进行 |
| `turn off autopilot` · `/autopilot:stop` | 单独说 `stop` 只会暂停(下一条消息会继续)。保存、提交并总结:已完成的工作、待你审阅的决定、等你处理的事项 |
| `roll everything back` | 先列出将丢失的内容,经你确认后重置到标签 `autopilot-start-…`。你自己的分支不受影响 |
| `remove autopilot completely` | 移除 hook,恢复你的状态栏,并删除它的文件 |

触发短语保持英文。必须包含“autopilot”一词:不含该词的说法(如“你自己做吧”)不会启动它,以免有人误触发无休止的运行。用 Shift+Tab 切换权限模式,避免 autopilot 停下来等待批准。

## 一次运行是什么样的

1. **Discover:** 阅读代码,运行构建和测试,对比 2–3 个同类项目,识别质量门禁。
2. **Bar:** 为一个完成的专业产品写出 10–30 条可验证的标准。
3. **架构:** 与项目规模相称;对难以逆转的决定,配有 ADR 和至少两个真实方案。
4. **Pre-mortem:** 每个回答都变成计划中的一项。
5. **Walking skeleton**,然后是**垂直切片**;每个切片在提交前都要满足 Definition of Done。
6. 计划清空时以及每隔几小时进行**严格评审**。如果连续两次严格评审都只发现细枝末节,autopilot 会自行关闭,并如实说明。

一切都记录在 `.claude/autopilot/log.md` 中;日志在上下文压缩后依然保留,下一次运行从它继续。

## 订阅额度

| 情形 | 行为 |
|---|---|
| 5 小时额度 ≥ 70% | 不启动。工作中超过时:完成或撤销当前改动,提交,并告知重置时间 |
| 每周额度 ≥ 70% | 先询问;只有回复 `yes-yes-yes`(不区分大小写,空格和连字符无关紧要)才会放行,仅限一次运行 |
| 周日,或距每周重置不足 24 小时 | 每周规则不适用 |
| 没有额度数据(API 密钥登录、会话刚开始的几秒内) | 额度规则不生效;autopilot 会在启动时说明 |

## 配置

可选文件 `~/.claude/autopilot.conf`(列出默认值):

| 名称 | 默认值 | 含义 |
|---|---|---|
| `five_hour_limit` | `70` | 5 小时额度阈值(%);`0` 表示禁用该规则 |
| `weekly_limit` | `70` | 每周额度阈值(%);`0` 表示禁用该规则 |
| `weekly_free_days` | `7` | 不适用每周规则的星期,1 = 周一 … 7 = 周日,用空格分隔;留空 = 无 |
| `idle_limit` | `3` | autopilot 关闭之前允许的无进展停止尝试次数;`0` 表示禁用 |
| `stale_minutes` | `30` | 所属会话静默超过这么多分钟即视为已消失(新的“enable autopilot”可以接管);`0` = 永不 |
| `lang` | `en` | 面板标签语言（13 种：`en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`；`zh`、`pt` 为别名）；状态栏只有 `en` 和 `ru` |

## 安全

- **不做任何不可逆的事。** 不 push、不部署、不删除项目之外的内容、不购买、不发消息。这类步骤会记入日志的“Waiting for you”。
- **回滚与分支。** Autopilot 首先创建并切换到分支 `autopilot/YYYYMMDD-HHMM`,把你对*已跟踪*文件的未提交改动以“State before autopilot”提交到该分支,然后打上标签 `autopilot-start-…`。你的原分支不受影响。之后每一步都是独立的本地提交,只包含它改动的文件(绝不使用 `git add -A`)。
- **不使用真实凭据。** 不使用你的真实账户、API 密钥、付费 API 或生产系统,也不做任何全局安装。对于长时间无人值守的运行,容器或虚拟机最为安全。
- **诚实原则。** 明确禁止削弱测试或门禁、未经验证就打勾、夸大完成度。
- **空转保护。** 连续三次无进展的停止尝试会关闭 autopilot。

完整文档:[README.md(英文)](README.md)。
