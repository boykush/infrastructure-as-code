# /secrets/digitalocean/cluster

DigitalOcean の Personal access token。この repo の Terraform と、doctl でクラスタを扱う workflow（node pool の停止・再開・状態、finlake sync、External Secrets Credential）が使う。

## 発行する

1. <https://cloud.digitalocean.com/account/api/tokens> の **Personal access tokens** で **Generate New Token** を押す。
2. 次のように入れる。
   - Token name: `digitalocean-cluster-personal-access-token`
   - Expiration: 付ける
   - Scopes: **Custom Scopes** を選び、次の 15 個だけにチェックを入れる。

     | リソース | チェックするもの | 使う場所 |
     | --- | --- | --- |
     | kubernetes | create・read・update・delete・access_cluster（全部） | クラスタと node pool の管理、kubeconfig の取得 |
     | vpc | create・read・update・delete（全部） | クラスタの VPC |
     | tag | create・read | クラスタに付く tag |
     | account | read | doctl の認証 |
     | actions | read | kubernetes の各 scope が前提にしている |
     | regions | read | 同上 |
     | sizes | read | 同上 |

     droplet は付けていない。付けると Node Pool Status の workflow が worker の droplet 一覧も出せるようになる（無くても動く）。
3. 値は作成時の1回しか表示されない。AI が示すコマンドのプロンプトに貼るまで、画面を閉じない。

## 古い token を消す

AI から「新しい token で通った」と聞いたら、同じ画面で新しいもの以外を消す。
