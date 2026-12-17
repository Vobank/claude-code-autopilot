# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [**日本語**](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md) プラグイン用のライブパネルで、Claude Code がチャットの横に表示します。ターミナル、デスクトップアプリ、VS Code、Claude モバイルアプリ(Remote Control 経由)で使えます。

表示内容:

- このプロジェクトで autopilot がオンかどうか、どのセッションが実行を所有しているか、期限までの残り時間。
- 目標、実行が今取り組んでいること、最後に完了したステップ、進捗。`.autopilot/log.md`(古いバージョンのプラグインで開始した実行では `.claude/autopilot/log.md`) から読み取ります。
- 5時間上限と週次上限のバー。autopilot が停止するしきい値とリセットまでの時間も表示します。
- しきい値(`five_hour_limit`、`weekly_limit`、`idle_limit`)を変更するボタン。`~/.claude/autopilot.conf` に直接保存されます(コメントとその他の行は保持されます)。
- **Stop autopilot** ボタン(実行を所有するセッションのみ)。別ファイル `.claude/autopilot/stop`(`stop=1`)を書き込みます。セッションの次の停止時に Stop フックが実行をオフにし、現在のステップを終えてコミットし、要約します。編集の途中で打ち切られることはありません。
- 実行が自動で停止したとき、または「Waiting for you」に項目が追加されたときの通知(Remote Control を接続していればスマートフォンに届きます)。

autopilot がオンのプロジェクトでセッションを開始すると、パネルは自動で開きます。いつでも `/autopilot-panel` で開けます。ラベルは `autopilot.conf` の `lang=`(`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`。別名 `zh`、`pt`。それ以外は `en`)に従います。

## インストール

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

function hook プラグインに対応した Claude Code(2.1.330 以降)が必要です。`autopilot` プラグインまたはスタンドアロンの autopilot と併用できます。プロジェクトの `.claude/autopilot/` と `.autopilot/` のファイルを読み取り、書き込むのは次の3つだけです。しきい値ボタンを押したときの `autopilot.conf`、Stop を押したときの `.claude/autopilot/stop`、そして各ターンの後に、Claude Code がこのセッションについて報告する上限の数値から書き出す `~/.claude/autopilot-usage` です。これにより、ターミナルのステータスラインがない環境(デスクトップアプリ、VS Code、モバイル)でも、フックの上限データが最新に保たれます。ネットワーク呼び出しは行いません。

## 開発

```
claude plugin validate panel
claude plugin test panel
```

完全なドキュメント: [README.md(英語)](README.md)。
