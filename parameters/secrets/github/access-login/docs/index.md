# /secrets/github/access-login

Cloudflare Access の GitHub ログインに使う OAuth App の Client secret。infrastructure-as-code の Terraform が
Access の identity provider（`terraform/access.tf`）に渡す。期限は無く、漏れたときと OAuth App を作り直したときだけ替える。

OAuth App は GitHub の [Settings → Developer settings → OAuth Apps](https://github.com/settings/developers) にある。
Client ID が `terraform/access.tf` の `client_id` と同じものがそれ。

## secret を足す

1. OAuth App を開き、**Generate a new client secret** を押す。GitHub は secret を複数持てるので、古い方はまだ消さない。
2. 値は作成時の1回しか表示されない。AI が示すコマンドのプロンプトに貼るまで、画面を閉じない。
3. AI から「apply で Cloudflare に届いた」と聞いたら、Access の内側（Backstage など）を開き、GitHub でログインできるか確かめる。

## 古い secret を消す

ログインできたら、同じ画面で新しいもの以外の secret を **Delete** する。

## 作り直す

OAuth App が消えたときだけ。**New OAuth App** で次のように入れ、secret を足すところから上と同じ。
Client ID が変わるので、AI に伝えて `terraform/access.tf` も替えてもらう。

- Homepage URL: `https://boykush-zt.cloudflareaccess.com`
- Authorization callback URL: `https://boykush-zt.cloudflareaccess.com/cdn-cgi/access/callback`
