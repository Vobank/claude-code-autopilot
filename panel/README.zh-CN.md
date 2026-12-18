# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [**简体中文**](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md) 插件的实时面板,由 Claude Code 绘制在聊天旁边:可用于终端、桌面应用、VS Code 和 Claude 移动应用(通过 Remote Control)。

它显示:

- 此项目中 autopilot 是否开启、哪个会话拥有这次运行,以及距截止时间的剩余时间;
- 目标、当前运行正在做什么、最近完成的步骤和完成度,均读取自 `.autopilot/log.md`(由旧版插件启动的运行则为 `.claude/autopilot/log.md`);
- 5 小时和每周订阅额度的进度条,附带 autopilot 停止的阈值和距重置的时间;
- 用于修改阈值(`five_hour_limit`、`weekly_limit`、`idle_limit`)的按钮,直接保存到 `~/.claude/autopilot.conf`(保留注释和其他行);
- **Stop autopilot** 按钮(仅在拥有该次运行的会话中可用):它写入单独的文件 `.claude/autopilot/stop`(`stop=1`)。会话下一次停止时,Stop hook 会关闭运行;运行会完成当前步骤、提交并总结。不会在编辑中途被打断;
- 当运行自行停止或在“Waiting for you”下新增事项时发出通知(连接 Remote Control 后会送达你的手机)。

在 autopilot 已开启的项目中启动会话时,面板会自动打开。随时可用 `/autopilot-panel` 打开。标签语言遵循 `autopilot.conf` 中的 `lang=`(`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`；别名 `zh`、`pt`；其他值按 `en`)。

## 安装

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

需要支持 function hook 插件的 Claude Code 版本(2.1.330 或更高);可与 `autopilot` 插件或独立安装的 autopilot 配合使用。它只读取项目 `.claude/autopilot/` 和 `.autopilot/` 下的文件,且只写入三样东西:按下阈值按钮时写 `autopilot.conf`;按下 Stop 时写 `.claude/autopilot/stop`;以及每个回合之后,根据 Claude Code 为本会话报告的额度数值写 `~/.claude/autopilot-usage`。这样在没有终端状态栏的环境(桌面应用、VS Code、移动端)中,hook 的额度数据也能保持最新。它不进行任何网络调用。

## 开发

```
claude plugin validate panel
claude plugin test panel
```

完整文档:[README.md(英文)](README.md)。
