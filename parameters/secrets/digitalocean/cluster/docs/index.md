# /secrets/digitalocean/cluster

DigitalOcean の Personal access token。この repo の Terraform と、doctl でクラスタを扱う workflow（node pool の停止・再開・状態、finlake sync、External Secrets Credential）が使う。

## 発行する

1. <https://cloud.digitalocean.com/account/api/tokens> の **Personal access tokens** で **Generate New Token** を押す。
2. 次のように入れる。
   - Token name: `digitalocean-cluster-personal-access-token`
   - Expiration: 付ける
   - Scopes: **Custom Scopes** を選び、`terraform/providers.tf` の `provider "digitalocean"` のコメントにあるものだけを付ける
3. 値は作成時の1回しか表示されない。AI が示すコマンドのプロンプトに貼るまで、画面を閉じない。

## 古い token を消す

AI から「新しい token で通った」と聞いたら、同じ画面で新しいもの以外を消す。
