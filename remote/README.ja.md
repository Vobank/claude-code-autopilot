# Autopilot Remote — autopilot のスマホアプリ

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [**日本語**](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md) が何をしているかをスマホで確認し、操作できます。現在のステップ、進捗、期限、サブスクリプションの上限、あなた待ちの項目、完全なログに加えて、**Claude への指示の送信**や**実行の停止**もできます。

## クイックスタート

1. Claude Code でインストールします:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. autopilot が動いているプロジェクトで、**「autopilot のスマホアプリを起動して」**と言います(または `/autopilot-remote:start` を実行)。
3. パソコンにペアリングページが開きます。その QR コードをスマホのカメラで読み取ります。

スマホはパソコンと同じ Wi-Fi に接続するか、外出先では両方を [Tailscale](https://tailscale.com) に接続してください。
Android アプリ([Releases](https://github.com/Vobank/claude-code-autopilot/releases) の APK)か、任意のスマホブラウザを使えます。

## できること

- 現在のステップ、進捗、期限、制限、あなたの対応待ち、ログ、ライブセッション(`/api/session`)を**見る**。
- **操作する:** Claude に指示を送る、実行を一時停止・再開・停止する。
- **判断する:** autopilot が自分で下した選択を承認、拒否、または質問する。
- 電源が切れている**パソコンを起こす**(任意の [vobank-wake](https://github.com/Vobank/vobank-wake) を使用)。
- **13 言語**のインターフェース、ライト/ダークテーマ。クラウドもアカウントも不要で、パソコン上の小さなサーバーだけで動きます。

## セキュリティ

サーバーは平文の HTTP(TLS なし)で動作し、デフォルトではすべてのネットワークインターフェース(`0.0.0.0`)で待ち受けるため、同じネットワーク内の誰でも接続できます。すべてのリクエストは、パソコンの画面(QR コード)にだけ表示されネットワークには決して流れないトークンで署名されているので、ネットワーク上の第三者はコマンドを送ったり、リクエストを再送・改ざんしたりできません。ただし**何も暗号化されません**。状態、ログ、ライブセッション、あなたの指示は、ネットワークを盗聴する人に読まれる可能性があり、スマホのブラウザ(Android アプリではない場合)ではページのコード自体が認証されないため、中間者に差し替えられてトークンを盗まれるおそれがあります。安全な構成:信頼できる自宅ネットワーク、または [Tailscale](https://tailscale.com)(`tailscale serve`)などのトンネル/VPN の背後で `--local`(127.0.0.1 のみ待ち受け)を使うこと。サーバーをインターネットに公開しないでください。詳細: [docs/security.md](docs/security.md)。

## ドキュメント

- [ガイド](docs/guide.md) (英語): ペアリング、すべての機能、外出先での利用、サーバーのオプション、Android アプリのビルド、テスト
- [セキュリティ](docs/security.md) (英語): 脅威モデル、データの流れ、すべてのルール

完全なドキュメント：[README.md（英語）](README.md)
