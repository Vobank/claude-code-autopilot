# Autopilot Remote — autopilot のスマホアプリ

[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**日本語**](README.ja.md) | [한국어](README.ko.md) | [Türkçe](README.tr.md) | [Polski](README.pl.md) | [Українська](README.uk.md)

[autopilot](../README.md) が何をしているかをスマホで確認し、操作できます。現在のステップ、進捗、期限、サブスクリプションの上限、あなた待ちの項目、完全なログに加えて、**Claude への指示の送信**や**実行の停止**もできます。

- **Android アプリ**（APK は [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)）または**任意のスマホブラウザー**（ホーム画面に追加できます。iPhone ではホーム画面のアイコンが独自のストレージを持つため、ペアリングリンクを一度そこに貼り付けてください）。
- **クラウドもアカウントも不要：** パソコン上の小さなサーバー（Python 3.9+、標準ライブラリのみ）がアプリを配信し、ペアリング済みのスマホにだけ応答します。
- **オフライン対応：** パソコンに接続できないときは、最後のデータを保持し、最終更新時刻を表示し、間隔を延ばしながら再試行します（「再試行」ボタンで即時）。送ったメッセージは Claude が受け取るまで「送信待ち」、受け取ると「配信済み」と表示されます。
- パソコンからの返信にも署名が付きます。検証に失敗した返信は表示されません（「返信が正規のものではありません」）。
- **12 言語**の UI、ライトとダークのテーマ。

## インストール

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

次に、autopilot を動かしているプロジェクトで Claude に **「start the autopilot phone app」** と頼みます（または `/autopilot-remote:start` を実行）。Claude がサーバーをバックグラウンドで起動します。

Claude Code プラグインなしの場合：`python3 remote/server/autopilot_remote.py --project /path/to/project`（Windows：`py remote\server\autopilot_remote.py --project C:\path\to\project`）。

## スマホをペアリングする

1. サーバーは、パソコンのブラウザーで**ペアリングページ**を自動的に開きます。これは Web アドレスではなく、非公開のローカルファイル `<config>/autopilot-remote/pair.html` です。サーバーにペアリング用 URL はありません。開きたくない場合は `--no-browser` を使います。`--local` で `--host` がない場合、QR コードは 127.0.0.1 を指すので、スマホで読み取るには `--host` を設定してください。
2. スマホのカメラで QR コードを読み取ります。**Android アプリ**の場合は先に APK をインストールします（Releases ページ → `autopilot-remote-<version>.apk`）。**ブラウザー**の場合はブラウザーでアプリが開き、*ホーム画面に追加*でアイコンを作れます。
3. スマホとパソコンは同じネットワークにある必要があります。Windows では、求められたら Python を**プライベートネットワーク**でファイアウォールから許可してください。

すべてのスマホのペアリングを解除するには、サーバーを停止し、`--new-token` を付けて起動し直します。

## できること

| スマホで | パソコンで起きること |
|---|---|
| 状態を見る | `.claude/autopilot/on` と `log.md` を読み取ります。上限は `~/.claude/autopilot-usage` から取得し、`autopilot.conf` の `five_hour_limit` / `weekly_limit` と照らして表示します |
| 指示を送る | ファイルを 1 つ書き込みます：`<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg`（プロジェクトの外、アトミックに書き込み。未配信は最大 20 件、各 2000 文字）。所有セッションの次の停止時に、その Stop hook がすべてを順番どおり、丸ごと、あなたからのメッセージとして Claude に渡し、`.sent` に名前を変え、それが始めたターンの次の停止時に削除します（その理由が失われた場合、配信から 1 日以内なら新しいターンが「再送」と記して再度受け取ります）。 |
| 停止 | `.claude/autopilot/stop` を書き込みます（autopilot パネルの Stop と同じファイル）。Claude は現在のステップを終え、コミットして要約します。 |
| 一時停止 / 再開 | `.claude/autopilot/paused-user` を作成または削除します。Claude は現在のステップを終えて待機し、再開でファイルが削除されます。Claude がすでに待機中なら、コンピューターで何かメッセージを入力してください。 |
| ログを開く | `log.md` を表示します（最後の 64 KB まで） |

autopilot で動いて**いない**セッションと話すには、公式 Claude アプリの Remote Control を使ってください。Autopilot Remote はそれを補い、ひと目で分かるダッシュボードを提供し、スマホ側に Claude アカウントは不要です。

## 外出先から

サーバーはローカルネットワーク上では平文の HTTP で通信します。どこからでも接続するには、両方のデバイスを [Tailscale](https://tailscale.com)（個人利用は無料、エンドツーエンド暗号化）に参加させます：

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` はこのコンピューターのみで待ち受けます（Tailscale serve がそこへ転送します）。`--host` は記憶され、そのアドレスがペアリング QR コードに入ります。ポート転送でサーバーを公開インターネットに**さらさない**でください。トンネル（例：Cloudflare Tunnel）を使う場合も、トンネル側のアクセス制御で保護してください。

## 電源が切れている PC を起動する(任意、vobank-wake)

電源が切れたパソコンはスマホに応答できません。[vobank-wake](https://github.com/Vobank/vobank-wake)(`/plugin install wake@vobank`)は別のプログラムで、自宅で常時稼働する小さな中継機(ルーター、Raspberry Pi、古いスマホ)が Wake-on-LAN パケットを送ります。そのペアリングリンク(`vobank-wake://pair?...`、QR コードが表示されます)を Android アプリで開くと、「パソコンに接続できません」画面に **PC の電源を入れる** ボタンが加わり、署名付きリクエストを行うリレー自身のページが開きます。**ウェイクリレーを削除** で取り消せます。PWA は案内するだけで(PWA は PC が配信するため)、使わない場合は何も変わりません。

## サーバーオプション

| オプション | 意味 |
|---|---|
| `--project DIR` | 監視するプロジェクト。複数指定可。`~/.claude/autopilot-remote.json` に記憶された一覧を**置き換えます**。デフォルト：記憶された一覧、なければカレントフォルダー |
| `--add-project DIR` | 記憶された一覧にプロジェクトを追加し、他は残します（start スキルが使用） |
| `--port N` | ポート（デフォルト 8787、記憶される） |
| `--local` | 127.0.0.1 のみで待ち受け（Tailscale serve やトンネルの背後用。記憶される）。`--host` がない場合、QR コードは 127.0.0.1 を指す |
| `--lan` | ローカルネットワークで再び待ち受け（記憶された `--local` を取り消す） |
| `--stop` | このコンピューターで動いているサーバーを停止。プロジェクトを追加するには再度起動する |
| `--host NAME` | ペアリングリンクのアドレス：名前/IP、または `https://pc.tailnet.ts.net` のような完全なオリジン（記憶される） |
| `--new-token` | 新しいトークンを発行。ペアリング済みのスマホはすべて再ペアリングが必要 |
| `--no-browser` | ペアリングページを自動で開かない（ファイルは書き込まれる） |
| `--autostart on\|off\|status` | ログイン時にサーバーを起動し、PC が起動していれば電話のページがいつでも使えるようにします（`on`、管理者権限不要）。`off` で解除、`status` で確認。一度プロジェクトで起動しておく必要があります（`/autopilot-remote:start`） |

## セキュリティ

- **トークンはネットワークを流れません。** ランダムな 256 ビットのトークン（`~/.claude/autopilot-remote.json`、モード 600）は、ペアリング QR コードで一度だけ共有されます（URL フラグメント内。ブラウザーは送信も記録もしません）。以降のすべての API 呼び出しには署名が付きます：ヘッダー `X-AR-Time`、`X-AR-Nonce`、`X-AR-Sig`（HMAC-SHA256）。リクエストは署名から 120 秒間有効で、各 nonce は一度しか受け付けられません。Wi-Fi を盗聴する人に見えるのは署名であってトークンではなく、リクエストの再送も改ざんもできません。
- **暗号化されていません。ご注意ください。** 状態、ログの文面、あなたの指示は LAN 上で平文の HTTP として流れ、Wi-Fi を盗聴する人に読まれる可能性があります。信頼できないネットワークでは Tailscale（暗号化）を使ってください。
- **管理できないネットワークでは、ブラウザーではなく Android アプリを使ってください。** Android アプリは Web アプリの独自のコピーを持ち、トークンを非公開ストレージに保持します。ブラウザー/ホーム画面版は、コードをパソコンのアドレスから読み込み、トークンをそのアドレスのブラウザーストレージに保持します。そのため、スマホが後で別のネットワーク（ホテルの Wi-Fi など）に参加し、同じアドレスで別のマシンが応答した場合や、Wi-Fi 上の誰かがパソコンになりすました場合、そのマシンが独自のページを返してトークンを読み取れてしまいます。外出先でブラウザー版を使うときは `tailscale serve` 経由の HTTPS を使い、信頼できないネットワークでは疑わしければ `--new-token` で失効させてください。
- **ペアリング用エンドポイントはありません。** サーバーは `<config>/autopilot-remote/pair.html` を非公開のローカルファイルとして書き込んで開きます。`/pair` と `/pair/info` は存在しないため、リバースプロキシやトンネルからトークンが漏れることはありません。
- **スロットリング：** 失敗した署名のみがカウントされます（アドレスごとに 10 分で 20 回）。有効な署名がロックアウトされることはありません。接続は最大 32（アドレスごとに 8）、リクエストボディは最大 16 KB。
- **指示はプロジェクトの外に置かれます：** `<config>/autopilot-remote/inbox/<session id>/*.msg`、メッセージごとに 1 ファイルでアトミックに書き込み。未配信は最大 20 件、各 2000 文字。プロジェクト内のものがスマホのメッセージとして扱われることはないため、クローンしたリポジトリがメッセージを仕込むことはできません。
- **書き込み範囲は限定的：** サーバーが書き込むのは、これらのメッセージファイルと `stop`, `paused-user` のみです（あなたが挙げたプロジェクトで、autopilot の実行中だけ）。コマンドを実行することも、他のファイルを読むこともありません。
- **指示は設計上、信頼される入力です：** トークンを持つ人は、チャットに入力するのと同じように Claude に指示できます。ペアリングページと `~/.claude/autopilot-remote.json` はパスワードと同様に扱ってください。`--new-token` ですべてのスマホが失効します。

完全なドキュメント：[README.md（英語）](README.md)
