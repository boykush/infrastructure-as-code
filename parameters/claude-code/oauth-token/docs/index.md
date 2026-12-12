# /claude-code/oauth-token

Claude Code Actions が使う OAuth token。有効期間は1年。

## 発行する

1. 手元の端末で `claude setup-token` を実行し、開いたブラウザで承認する。
2. 表示された token を、AI が示すコマンドのプロンプトに貼る。

## 古い token

入れ替えても古い token は取り消されず、期限まで有効なまま残る。漏れたかもしれないときは、
[claude.ai の設定](https://claude.ai/settings) で Claude Code の接続を確かめて取り消す。
