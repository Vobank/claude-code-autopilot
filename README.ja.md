# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [**日本語**](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**ウェブサイト:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/ja/index.html) — Claude Code 向け Vobank プラグインをまとめて紹介

**Claude Code を、あなたがオフにするまで働き続けるシニアエンジニアリングチームに変えます。** Autopilot はコードを書く前にアーキテクチャを設計し、検証済みの縦割りスライスで構築し、変更のたびに品質ゲートを実行し、独立したレビュアーに作業を徹底的に検証させ、20分で「完了!」と言うことなく何時間も作業を続けます。

> 以下で使う用語が2つあります。**Bar** = 「完成」の定義で、プロジェクトに対する確認可能な基準を書き出したリストです。**Stop hook** = Claude がターンを終えようとしたときに実行される Claude Code の hook で、autopilot はこれを使って Claude を作業に戻します。

## 実行する前に

- **Git の安全性。** autopilot は新しいブランチ `autopilot/YYYYMMDD-HHMM` を作成して切り替え、*追跡対象*ファイルの未コミットの変更を「State before autopilot」としてそこにコミットし、開始地点にタグ `autopilot-start-YYYYMMDD-HHMM` を付けます。あなた自身のブランチには触れません。それ以降はローカルコミットのみで、push は一切行いません。`roll everything back` と言えばタグの時点に戻ります。リポジトリがない場合は、ローカルで `git init` を実行し(ホームディレクトリやファイルシステムのルートでは決して実行しません)、`.gitignore` がなければ作成し、プロジェクトのファイルを出発点としてコミットします(シークレットは追跡されません)。git がなければロールバック地点はありません。`.claude/autopilot/`(その状態)は `.git/info/exclude` に追加されます。
- **変更される設定。** `~/.claude/settings.json`:`statusLine` を設定します(既存のものは保存され、引き続き表示されます)。そのステータスラインのスクリプトは `~/.claude/hooks/` にコピーされます。プロジェクトの `.claude/settings.local.json`:`CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` を `"1000"` に設定します(このプロジェクトのみ)。プロジェクトの共有設定が独自の `statusLine` を定義している場合は、`statusLine` も設定します。Claude Code が許可を求めることがあります。プロジェクト共有の `.claude/settings.json` は編集されません。完全な一覧とアンインストールは [README.md](docs/guide.md#uninstall) を参照してください。
- **初回の実行。** このブロック上限の設定は新しいセッションからしか適用されないため、最初の実行は約 8 ラウンドで止まることがあります。`claude --continue` と入力すれば続行します。

## インストール

Claude Code 内で:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

シェルから: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**2.2.x 以前からの更新:** 以前作業したプロジェクトでの最初の `enable autopilot` は一度だけ拒否されます。autopilot は、このコンピューターで自分が起動時に記録した状態だけを続けるためです。古い `.claude/autopilot` のファイルは読まずに `~/.claude/autopilot-untrusted/` へ移され、元に戻すコマンドが表示されます。それを実行して（最初からやり直すなら実行せず）、もう一度 `enable autopilot` と言ってください。

### 試してみる

Claude Code で任意のプロジェクトを開き、次のように入力します:

```
enable autopilot for 1 hour
```

1 時間後に自動で止まります。早く止めるには `turn off autopilot` と言ってください(`stop` だけでは一時停止にとどまります)。

任意: `/plugin install autopilot-panel@vobank` はチャットの横にライブパネルを追加します([panel/README.md](panel/README.md) を参照)。`/plugin install autopilot-remote@vobank` は、スマートフォンから実行を確認・操作するための小さなローカルサーバーとアプリを追加します([remote/README.md](remote/README.md) を参照)。

**要件:** Claude Code、bash(macOS/Linux は標準搭載、Windows は [Git for Windows](https://git-scm.com/download/win))。git は任意です(ロールバック地点)。上限ルールには claude.ai の Pro/Max ログインが必要で、そのときだけ Claude Code が上限の使用状況を報告します。 macOS: バージョン 2.2.0 から対応（/bin/bash 3.2、[#2](https://github.com/Vobank/claude-code-autopilot/issues/2)）。

## 使い方

| 入力する言葉 | 動作 |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | 開始します。ログがあれば、続きから再開します |
| `autopilot for 3 hours` · `autopilot until 8 am` | 期限付きで開始します。期限になるとフックが停止します |
| Esc → `how much is left?` · `/autopilot:status` | 進捗率(%)、残り時間(幅で表示)、残りの主要ブロック、あなたの対応待ち、上限の状況を表示します。作業は続きます |
| `turn off autopilot` · `/autopilot:stop` | `stop` だけでは一時停止にとどまります(次のメッセージで再開)。保存してコミットし、要約します(完了したこと、確認すべき判断、あなたの対応待ち) |
| `roll everything back` | 失われる内容を示し、確認後にタグ `autopilot-start-…` までリセットします。あなた自身のブランチには触れません |
| `remove autopilot completely` | フックを削除し、ステータスラインを元に戻し、ファイルを削除します |

起動フレーズは英語のままです。「autopilot」という単語が必須です。この単語を含まない言い方(「自分でやって」など)では起動しないので、誤って終わりのない実行を始めてしまうことはありません。承認待ちで止まらないよう、Shift+Tab で権限モードを切り替えてください。

## 実行の流れ

1. **Discover:** コードを読み、ビルドとテストを実行し、類似プロジェクト2〜3件と比較し、品質ゲートを検出します。
2. **Bar:** 完成したプロ品質の製品について、検証可能な基準を10〜30項目書き出します。
3. **アーキテクチャ:** プロジェクトの規模に合わせ、元に戻しにくい決定には ADR と少なくとも2つの現実的な選択肢を用意します。
4. **Pre-mortem:** 出てきた回答はすべて計画の項目になります。
5. **Walking skeleton** の後に**縦割りスライス**。各スライスはコミット前に Definition of Done を満たします。
6. 計画が空になったときと数時間ごとに**厳格レビュー**。厳格レビューが2回連続で些細な指摘しか見つけなければ、autopilot は自分で停止し、その旨を正直に伝えます。

すべて `.claude/autopilot/log.md` に記録されます。ログはコンテキスト圧縮後も残り、次回の実行はそこから続きます。

## サブスクリプションの上限

| 状況 | 動作 |
|---|---|
| 5時間上限 ≥ 70% | 開始しません。作業中に超えた場合は、現在の変更を完了または元に戻し、コミットして、リセット時刻を伝えます |
| 週次上限 ≥ 70% | まず確認します。`yes-yes-yes`(大文字小文字・スペース・ハイフンは問いません)という返答だけが、1回の実行に限り許可します |
| 日曜日、または週次リセットまで24時間未満 | 週次ルールは適用されません |
| 上限データなし(API キーでのログイン、セッション開始直後) | 上限ルールは無効になり、autopilot は開始時にその旨を伝えます |

## 設定

任意の `~/.claude/autopilot.conf`(既定値を記載):

| 名前 | 既定値 | 意味 |
|---|---|---|
| `five_hour_limit` | `70` | 5時間上限のしきい値(%)。`0` でルールを無効化 |
| `weekly_limit` | `70` | 週次上限のしきい値(%)。`0` でルールを無効化 |
| `weekly_free_days` | `7` | 週次ルールを適用しない曜日。1 = 月 … 7 = 日、スペース区切り。空 = なし |
| `idle_limit` | `3` | autopilot が停止するまでの、進捗なしの停止試行回数。`0` で無効化 |
| `stale_minutes` | `30` | 所有セッションがこの分数だけ無反応だと不在とみなされ、新たな「enable autopilot」で引き継げます。`0` = 引き継がない |
| `lang` | `en` | パネルの表示言語（13 コード: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`。別名 `zh`、`pt`）。ステータスラインは `en` と `ru` のみ |

## 安全性

- **元に戻せない操作はしません。** push、デプロイ、プロジェクト外での削除、購入、メッセージ送信は行いません。そうした手順はログの「Waiting for you」に記録されます。
- **ロールバックとブランチ。** Autopilot はまずブランチ `autopilot/YYYYMMDD-HHMM` を作成し、*追跡対象*ファイルの未コミット変更を「State before autopilot」としてそこにコミットし、タグ `autopilot-start-…` を付けます。元のブランチには触れません。以降の各ステップは、変更したファイルだけの個別のローカルコミットです(`git add -A` は使いません)。
- **実際の認証情報は使いません。** 実在のアカウント、API キー、有料 API、本番システムは使わず、グローバルには何もインストールしません。長時間の無人実行にはコンテナか VM が最も安全です。
- **誠実さ。** テストやゲートを弱めること、検証なしでチェックを付けること、進捗の水増しは明確に禁止されています。
- **空回り防止。** 進捗のない停止試行が3回続くと autopilot は停止します。

完全なドキュメント: [README.md(英語)](README.md)。
