# /cluster-secrets/finlake/finlake-r2-sync/FINLAKE_S3_ACCESS_KEY_ID

finlake が R2 のバケット `finlake` を読み書きする R2 API token の Access Key ID。`FINLAKE_S3_SECRET_ACCESS_KEY` と対で、
同じ token から出る。

## 発行する

1. [R2 → Manage API tokens](https://dash.cloudflare.com/?to=/:account/r2/api-tokens) で token を作る。
   - Token name: `cloudflare-finlake-r2`
   - 権限: Object Read & Write
   - 対象: バケット `finlake` だけ
   - 期限: 付ける
2. 出てきた Access Key ID と Secret Access Key を、AI が示すコマンドのプロンプトに 1 つずつ貼る。値は1回しか表示されない。

## 古い token を消す

AI から「新しい値で動いた」と聞いたら、同じ画面で古い token を消す。新旧が同じ名前で並ぶので、作成日で見分ける。
