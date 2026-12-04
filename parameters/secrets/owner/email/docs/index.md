# /secrets/owner/email

owner のメールアドレス。資格情報ではないが、public repo に置かないためにここにある。
Cloudflare Access が通す相手（`terraform/access.tf` の policy `Owner`）で、AWS の budget の通知先（`terraform/aws.tf`）でもある。

## 照合されるアドレスを確かめる

Access が照合するのは、GitHub がログインしたアカウントについて返すアドレスで、GitHub のプロフィールに見えるものとは
限らない。値を書く前・替える前に、Zero Trust ダッシュボードの
GitHub のログイン方法で **Test** を押し、返ってきた `email` を見る。そのアドレスを AI が示すコマンドのプロンプトに貼る。
