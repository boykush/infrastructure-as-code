# /secrets/github/access-login

Access の GitHub ログインに使う OAuth App の Client secret。期限は無く、替えるのは漏れたときだけ。

OAuth App は [Settings → Developer settings → OAuth Apps](https://github.com/settings/developers) の、
Client ID が `terraform/access.tf` と同じもの。

## 入れ替える

1. **Generate a new client secret** を押し、値を AI が示すプロンプトに貼る（値は1回しか出ない）。古い secret はまだ残す。
2. AI から apply が済んだと聞いたら、Backstage などに GitHub でログインできるか確かめる。
3. 通ったら、古い secret を **Delete** する。

## OAuth App が消えたら

**New OAuth App** で次のように作り、上の 1 から進める。新しい Client ID は AI に伝える。

- Homepage URL: `https://boykush-zt.cloudflareaccess.com`
- Authorization callback URL: `https://boykush-zt.cloudflareaccess.com/cdn-cgi/access/callback`
