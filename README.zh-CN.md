# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [**简体中文**](README.zh-CN.md) | [한국어](README.ko.md)

**网站:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/zh-CN/index.html) — Vobank 全部 Claude Code 插件一览

**让 Claude Code 一直为你的项目工作，直到你关掉它。**
Autopilot 在写代码之前先规划架构，按经过验证的纵向切片来构建，
每次改动都运行你的质量关卡，请独立评审者把成果逐项挑刺，
并且连续工作数小时，而不是二十分钟后就喊“完成了！”。

[它是怎么做出来的](docs/how-it-was-built.md)（英文）：谁做了什么，哪里出了问题。

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc， then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="演示运行中的 autopilot 手机应用：完成度从 30% 升到 100%,当前步骤和最近完成的事项随之变化" width="300"></p>
<p align="center"><sub>在手机上跟进运行进度；<a href="remote/README.md">手机应用</a>还可以发送指令并停止运行(演示项目)。</sub></p>

## 它能做什么

- **一直工作，直到你叫停。** Stop hook 会把 Claude 送回去继续工作。运行会在你发话、到达截止时间、触及用量上限，或连续两次独立评审只发现细枝末节时结束。如果它的会话中断（崩溃、重启），状态栏会提示并告诉你如何继续。
- **先规划，再构建。** 先有架构和一份写明可检验标准的 Bar，再进行经过验证的纵向切片。
- **用证据说话。** 每次改动都运行你的质量关卡，有独立评审者把关，并附上实际运行内容的凭据。
- **保护你的代码。** 使用带回滚标签的专用分支，只做本地提交，绝不 push；除非你开启 `deliver=pr`：那时它只推送这个分支，并开一个草稿 pull request 供你审阅。 需要口令或触摸确认的签名密钥不会让它卡住:在 `sign=auto`(默认)下,本次运行的提交改为不签名,不改动你的 git 配置,并告诉你合并时如何补签。每次启动前都会先检查它的安全防护是否正常工作。
- **尊重你的额度。** 在你设定的 5 小时和每周阈值(默认 70%;每周阈值默认在周日以及每周重置前的最后 24 小时内不生效)处停止，或在你为单次运行指定的数值处停止。它还会分配用量，避免某个窗口远早于重置就被用完(发送 "use it all" 可为当前窗口取消这一点)。

## 安装

在 Claude Code 中：

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

然后重启 Claude Code，运行 `/autopilot:try`：一次两分钟的检查，确认一切正常。也提供
引导式安装程序（[install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest)，[详情](install/README.md)）。

第一次 `enable autopilot` 之后，运行 `/autopilot:doctor`：它会检查用量限制数据和 Stop 钩子是否已设置好，并为每个问题给出修复方法。在状态栏运行过一次之前，出现“还没有用量限制数据”的警告是正常的。

**环境要求：** 支持插件的 Claude Code、bash（Windows 上为 [Git for Windows](https://git-scm.com/download/win)）、
用于回滚点的 git、Python 3（启动时用它注册记录额度的状态栏并设置拦截上限；没有它额度规则不会生效），以及用于额度规则的 claude.ai Pro 或 Max 登录。支持 Windows、Linux 和 macOS。主会话使用 Opus(Sonnet 和 Haiku 也能用，但效果较差);在 Fable 或 Mythos 上不会启动，请用 `/model opus` 切换。

**从 2.2.x 升级：** 在你以前运行过的项目中，首次启动会被拒绝一次。Autopilot 会把旧状态
放到一边，并打印一条把它放回去的命令。

## 使用

| 你说 | 会发生什么 |
|---|---|
| `enable autopilot` | 启动，或根据日志继续 |
| `enable autopilot for 3 hours` | 带截止时间启动 |
| `enable autopilot until 14% of the weekly limit` | 每周额度达到 14% 时停止 |
| 按 Esc，然后说 `how much is left?` | 完成度、剩余时间、等你处理的事项 |
| `turn off autopilot` · `/autopilot:stop` | 提交，并写出报告和摘要。单独的 `stop` 只会暂停 |
| `/autopilot:task <goal>` | 在隔离的平行世界中完成一项工作，然后给出报告([任务模式](docs/task-mode.md)) |
| `/autopilot:doctor` | 检查安装情况，并为每个问题给出修复办法 |

通过[手机应用](remote/README.md)在手机上跟进运行，或通过[面板](panel/README.md)在聊天旁边查看。

请允许常规命令或切换权限模式（Shift+Tab），否则 autopilot 会一直等待你的确认。长时间运行会消耗大量 token：这正是限额规则的用途。卸载方法：[Uninstall](docs/guide.md#uninstall)。

## 常见问题

**测试一直失败时它会怎么做?**
它会换一种方法,并撤销没有帮助的改动。失败 3 次后,它把该项连同原因记入 "Stuck",然后转去做其他工作。它绝不会为了变绿而削弱或删除测试或质量关卡。卡住的项目会出现在日志和最终报告中。如果连续多次停止都没有进展(`idle_limit`,默认 3),Stop 钩子会关闭自动驾驶。

## 文档

- [指南](docs/guide.md)（英文）：配置、额度、经验教训、安全、故障排查、卸载、开发
- [工作原理](docs/how-it-works.md) · [架构](docs/architecture.md) · [任务模式](docs/task-mode.md)
- [安全](SECURITY.md) · [更新日志](CHANGELOG.md) · [参与贡献](CONTRIBUTING.md)

## 许可证

[MIT](LICENSE)
