# /secrets/owner/email

owner のメールアドレス。Access が通す相手で、AWS の budget の通知先。資格情報ではないが、public repo に置かない。

## 書く値を確かめる

Access が照合するのは、GitHub がログイン時に返すアドレス（プロフィールの表示と違うことがある）。
Zero Trust ダッシュボードで GitHub のログイン方法の **Test** を押し、返ってきた `email` を AI が示すプロンプトに貼る。
