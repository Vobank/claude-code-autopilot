# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [**日本語**](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**ウェブサイト:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/ja/index.html) — Claude Code 向け Vobank プラグインをまとめて紹介

**Claude Code を、あなたがオフにするまでプロジェクトで働き続けさせます。**
Autopilot はコードを書く前にアーキテクチャを設計し、検証済みの縦割りスライスで構築し、
変更のたびに品質ゲートを実行し、独立したレビュアーに作業を徹底的に検証させ、
20分で「完了!」と言うことなく何時間も作業を続けます。

[どのように作られたか](docs/how-it-was-built.md)（英語）：誰が何をしたか、何がうまくいかなかったか。

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="デモ実行中の autopilot スマートフォンアプリ:達成度が 30% から 100% へ上がり、現在のステップと最後に完了した項目が切り替わる" width="300"></p>
<p align="center"><sub>実行の様子をスマートフォンで確認できます。<a href="remote/README.md">スマートフォンアプリ</a>からは指示の送信や停止もできます(デモ用プロジェクト)。</sub></p>

## できること

- **止めるまで働き続けます。** Stop hook が Claude を作業に戻します。実行は、あなたの指示、期限、使用量の上限、または独立したレビューが2回続けて些細な指摘しか出さなかったときに終わります。セッションが落ちた場合（クラッシュや再起動）は、ステータスラインがそれと再開方法を知らせます。
- **作る前に計画します。** まずアーキテクチャと、確認可能な基準を書き出した Bar を用意し、そのうえで検証済みの縦割りスライスで進めます。
- **作業を証明します。** 変更のたびに品質ゲートを実行し、独立したレビュアーが確認し、実際に何が実行されたかの記録を残します。
- **コードを守ります。** ロールバック用タグ付きの専用ブランチを使い、コミットはローカルのみで、push は一切しません。 ただし `deliver=pr` を有効にすると、そのブランチだけをプッシュし、確認用のドラフト pull request を開きます。 パスフレーズやタッチを求める署名鍵でも止まりません。`sign=auto`(既定)ではその実行のコミットを署名なしで作り、git の設定は変更せず、マージ時の署名方法を案内します。起動のたびに、まず安全ガードが動作するかを確認します。
- **上限を守ります。** あなたが設定した 5 時間枠と週次のしきい値(既定は 70%。週次のしきい値は既定で日曜日と週次リセット前の 24 時間には適用されません)、または 1 回の実行に対して指定した値で停止します。また、枠がリセットよりずっと前に使い切られないよう消費を配分します(「use it all」と送ると現在の枠ではこれを解除します)。

## インストール

Claude Code で:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

その後 Claude Code を再起動し、`/autopilot:try` を実行してください。すべてが動作することを確かめる 2 分間のチェックです。ガイド付きインストーラーも
あります([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest)、[詳細](install/README.md))。

最初に `enable autopilot` を実行したあと、`/autopilot:doctor` を実行してください。上限データと Stop フックが設定されているかを確認し、問題ごとに修正方法を示します。ステータスラインが一度実行されるまでは、上限データがまだないという警告が出ても正常です。

**必要なもの:** プラグインに対応した Claude Code、bash(Windows では [Git for Windows](https://git-scm.com/download/win))、
ロールバック地点のための git、Python 3(開始時に、上限を記録するステータスラインの登録とブロック上限の設定に使います。なければ上限は適用されません)、上限ルールのための claude.ai の Pro または Max のログイン。Windows、Linux、macOS に対応しています。メインセッションは Opus で動かします(Sonnet と Haiku でも動きますが劣ります)。Fable や Mythos では起動しません。`/model opus` で切り替えてください。

**2.2.x からのアップグレード:** 以前に実行したことのあるプロジェクトでの最初の起動は、一度だけ拒否されます。Autopilot は古い状態を
別の場所に退避し、それを元に戻すコマンドを 1 つ表示します。

## 使い方

| 言うこと | 起きること |
|---|---|
| `enable autopilot` | 開始します。またはログから再開します |
| `enable autopilot for 3 hours` | 期限付きで開始します |
| `enable autopilot until 14% of the weekly limit` | 週次の上限が 14% に達したら停止します |
| Esc を押してから `how much is left?` | 達成度、残り時間、あなたの対応待ちの項目 |
| `turn off autopilot` · `/autopilot:stop` | コミットし、レポートとサマリーを書きます。`stop` だけでは一時停止するだけです |
| `/autopilot:task <goal>` | 隔離された並行世界で 1 つの仕事をこなし、レポートを出します([タスクモード](docs/task-mode.md)) |
| `/autopilot:doctor` | インストールを点検し、問題ごとに対処法を示します |

実行の様子は[スマートフォンアプリ](remote/README.md)でスマートフォンから、または[パネル](panel/README.md)でチャットの隣で確認できます。

ルーチンのコマンドを許可するか、権限モードを切り替えてください(Shift+Tab)。そうしないと autopilot はあなたの承認を待ち続けます。長い実行は多くのトークンを使います。そのための制限ルールです。削除方法: [Uninstall](docs/guide.md#uninstall)。

## FAQ

**テストが失敗し続けるとどうなりますか?**
別のアプローチを試し、効果のなかった変更は元に戻します。3回失敗すると、その項目を理由とともに「Stuck」に記録し、ほかの作業に移ります。テストや品質ゲートを弱めたり削除したりして成功させることはありません。行き詰まった項目はログと最終レポートに載ります。進捗のないまま何度か停止が続くと(`idle_limit`、既定は3)、Stop フックがオートパイロットをオフにします。

## ドキュメント

- [ガイド](docs/guide.md)(英語): 設定、上限、レッスン、安全性、トラブルシューティング、アンインストール、開発
- [仕組み](docs/how-it-works.md) · [アーキテクチャ](docs/architecture.md) · [タスクモード](docs/task-mode.md)
- [セキュリティ](SECURITY.md) · [変更履歴](CHANGELOG.md) · [コントリビュート](CONTRIBUTING.md)

## ライセンス

[MIT](LICENSE)
