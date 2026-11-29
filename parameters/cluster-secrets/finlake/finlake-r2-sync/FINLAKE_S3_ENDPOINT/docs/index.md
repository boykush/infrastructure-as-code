# /cluster-secrets/finlake/finlake-r2-sync/FINLAKE_S3_ENDPOINT

finlake が R2 に繋ぐ S3 エンドポイント。Cloudflare の account が変わったときだけ変わる。

## 値を見る

[R2 の Overview](https://dash.cloudflare.com/?to=/:account/r2/overview) の Account Details にある S3 API の URL から、
`https://` を除いたもの（`<account_id>.r2.cloudflarestorage.com`）を AI に渡す。
