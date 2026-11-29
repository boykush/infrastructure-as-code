# /secrets/cloudflare/edge

Cloudflare の Account API token。infrastructure-as-code の Terraform が tunnel・Access・DNS・R2 を作るのに使う。
期限が切れると、plan が `data.cloudflare_zones.this` の `403 Invalid access token` で止まる。

token は [Manage Account → Account API Tokens](https://dash.cloudflare.com/?to=/:account/api-tokens) にある。
名前は `cloudflare-edge-api-token`。

## 期限を延ばす

token の **Edit** から TTL を延ばす。値は変わらないので、AI に頼むことは無い。
Edit が `An unexpected error occurred.` で保存できないときは、下の「値を入れ替える」に進む。

## 値を入れ替える

漏れたかもしれないときと、期限を延ばせないとき。token の **Roll** を押すと、名前と権限はそのままで値だけが
新しくなり、前の値はその場で使えなくなる。値は1回しか表示されないので、AI が示すコマンドのプロンプトに貼るまで
画面を閉じない。

## 作り直す

token が消えたときだけ。**Create Token → Custom token** で次のように入れ、値は上と同じく AI が示すプロンプトに貼る。

- Token name: `cloudflare-edge-api-token`
- Permissions:
  - Account: Cloudflare Tunnel（Edit）、Workers R2 Storage（Edit）、Access: Apps and Policies（Edit）、
    Access: Organizations, Identity Providers, and Groups（Edit）
  - Zone: DNS（Edit）、Zone（Read）
- Zone Resources: `boykush.com` だけ
- TTL: 付ける
