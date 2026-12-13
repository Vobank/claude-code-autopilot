# Autopilot Remote — autopilot 手机应用

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [**简体中文**](README.zh-CN.md) | [한국어](README.ko.md)

在手机上查看 [autopilot](../README.md) 正在做什么并进行控制：当前步骤、完成度、截止时间、订阅额度、等待你处理的事项、完整日志，还可以**向 Claude 发送指令**或**停止运行**。

## 快速开始

1. 在 Claude Code 中安装:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. 在运行 autopilot 的项目里说**“启动 autopilot 手机应用”**(或运行 `/autopilot-remote:start`)。
3. 电脑上会打开一个配对页面。用手机相机扫描其中的二维码。

手机必须与电脑在同一个 Wi-Fi 下;外出时,两者都要接入 [Tailscale](https://tailscale.com)。
可使用 Android 应用([Releases](https://github.com/Vobank/claude-code-autopilot/releases) 中的 APK)或任意手机浏览器。

## 你可以做什么

- **查看**当前步骤、进度、截止时间、额度、等你处理的事项、日志和实时会话(`/api/session`)。
- **操控:**向 Claude 发送指令,暂停、继续或停止运行。
- **决策:**批准、否决或询问 autopilot 自行做出的选择。
- 电脑关机时可**唤醒电脑**,需要可选的 [vobank-wake](https://github.com/Vobank/vobank-wake)。
- 界面支持 **13 种语言**,有浅色和深色主题。无需云端和账号:只是你电脑上的一个小型服务器。

## 安全

服务器使用明文 HTTP(无 TLS),默认监听所有网络接口(`0.0.0.0`),因此同一网络中的任何人都能连接到它。每个请求都用令牌签名,该令牌只显示在你的电脑上(二维码),从不经网络传输,所以网络中的其他人无法发送指令,也无法重放或篡改请求。但是**没有任何内容被加密**:状态、日志文本、实时会话和你的指令都可能被嗅探网络的人读取;在手机浏览器(而非 Android 应用)中,页面代码本身未经认证,中间人可以替换它并窃取令牌。安全的用法:可信的家庭网络,或在 [Tailscale](https://tailscale.com)(`tailscale serve`)或其他隧道/VPN 之后使用 `--local`(仅监听 127.0.0.1)。切勿将服务器暴露到互联网。详情:[docs/security.md](docs/security.md)。

## 文档

- [指南](docs/guide.md) (英文): 配对、所有功能、外出使用、服务器选项、构建 Android 应用、测试
- [安全](docs/security.md) (英文): 威胁模型、数据流、所有规则

完整文档：[README.md（英文）](README.md)
