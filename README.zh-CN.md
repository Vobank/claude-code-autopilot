# Autopilot for Claude Code

[English](README.md) | [Русский](README.ru.md) | [**简体中文**](README.zh-CN.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Türkçe](README.tr.md) | [Polski](README.pl.md) | [Українська](README.uk.md)

**让 Claude Code 变成一支资深工程团队,一直工作到你说“stop”。** Autopilot 在写代码之前先规划架构,以经过验证的垂直切片逐步构建,在每次改动时运行你的质量门禁(quality gates),请独立的评审者对成果挑刺,并持续工作数小时,而不是二十分钟后就喊“完成!”。

## 安装

**作为插件安装(推荐)**,在 Claude Code 中:

```
/plugin install autopilot --marketplace Vobank/claude-code-autopilot
```

或分两步(旧版 Claude Code 也适用):

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

在 shell 中:`claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`。

可选:`/plugin install autopilot-panel@vobank` 会在聊天旁添加实时面板(见 [panel/README.md](panel/README.md));`/plugin install autopilot-remote@vobank` 会添加一个本地小型服务器和应用,用手机查看并控制运行(见 [remote/README.md](remote/README.md))。

**环境要求:**Claude Code;bash(macOS/Linux 自带,Windows 需安装 [Git for Windows](https://git-scm.com/download/win));git 为可选(用作回滚点)。额度规则需要 claude.ai Pro/Max 登录,只有这样 Claude Code 才会报告额度用量。

首次启动时，autopilot 会在项目的 `.claude/settings.local.json` 中把 `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` 设为 `"1000"`。该变量只在新会话中生效，所以第一次运行可能在大约 8 轮后结束：用 `claude --continue` 继续即可。

## 使用方法

| 说 | 效果 |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` · `включи автопилот` | 启动。如果已有日志,则从上次中断处继续 |
| `autopilot for 3 hours` · `autopilot until 8 am` | 带截止时间启动;到点由 hook 关闭 |
| Esc → `how much is left?` · `/autopilot:status` | 完成度(%)、剩余时间(区间)、主要剩余部分、等你处理的事项、额度。工作继续进行 |
| Esc → `stop` · `/autopilot:stop` | 保存、提交并总结:已完成的工作、待你审阅的决定、等你处理的事项 |
| `roll everything back` | 先列出将丢失的内容,经你确认后重置到标签 `autopilot-start-…`。你自己的分支不受影响 |
| `remove autopilot completely` | 移除 hook,恢复你的状态栏,并删除它的文件 |

触发短语保持英文(俄文 `включи автопилот` 同样有效)。必须包含“autopilot”一词:不含该词的说法(如“你自己做吧”)不会启动它,以免有人误触发无休止的运行。用 Shift+Tab 切换权限模式,避免 autopilot 停下来等待批准。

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
| 每周额度 ≥ 70% | 先询问;只有回复 `yes-yes-yes`(`да-да-да`;不区分大小写,空格和连字符无关紧要)才会放行,仅限一次运行 |
| 周日,或距每周重置不足 24 小时 | 每周规则不适用 |
| 没有额度数据(API 密钥登录、会话刚开始的几秒内) | 额度规则不生效;autopilot 会在启动时说明 |

## 配置

可选文件 `~/.claude/autopilot.conf`(列出默认值):

| 名称 | 默认值 | 含义 |
|---|---|---|
| `five_hour_limit` | `70` | 5 小时额度阈值(%);`0` 表示禁用该规则 |
| `weekly_limit` | `70` | 每周额度阈值(%);`0` 表示禁用该规则 |
| `weekly_free_days` | `7` | 不适用每周规则的星期,1 = 周一 … 7 = 周日,用空格分隔;留空 = 无 |
| `idle_limit` | `6` | autopilot 关闭之前允许的无进展停止尝试次数;`0` 表示禁用 |
| `stale_minutes` | `30` | 所属会话静默超过这么多分钟即视为已消失(新的“enable autopilot”可以接管);`0` = 永不 |
| `lang` | `en` | 面板标签语言（12 种：`en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `ja` `ko` `tr` `pl` `uk`；`zh`、`pt` 为别名）；状态栏只有 `en` 和 `ru` |

## 安全

- **不做任何不可逆的事。** 不 push、不部署、不删除项目之外的内容、不购买、不发消息。这类步骤会记入日志的“Waiting for you”。
- **回滚与分支。** Autopilot 首先创建并切换到分支 `autopilot/YYYYMMDD-HHMM`,把你对*已跟踪*文件的未提交改动以“State before autopilot”提交到该分支,然后打上标签 `autopilot-start-…`。你的原分支不受影响。之后每一步都是独立的本地提交,只包含它改动的文件(绝不使用 `git add -A`)。
- **不使用真实凭据。** 不使用你的真实账户、API 密钥、付费 API 或生产系统,也不做任何全局安装。对于长时间无人值守的运行,容器或虚拟机最为安全。
- **诚实原则。** 明确禁止削弱测试或门禁、未经验证就打勾、夸大完成度。
- **空转保护。** 连续六次无进展的停止尝试会关闭 autopilot。

完整文档:[README.md(英文)](README.md)。
