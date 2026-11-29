# /secrets/hcp-terraform/owners

HCP Terraform の `owners` team の Team token。どの repo の CI が読むかは `terraform/aws.tf` の `local.terraform_secrets`（この repo）と `terraform/variables.tf` の `secret_readers`（ほかの repo）が持つ。
期限の 30 日前と 7 日前に HCP Terraform から通知のメールが来る。期限は後から延ばせないので、入れ替えは作り直しになる。

## 発行する

1. <https://app.terraform.io/app/boykush/settings> の **API Tokens → Team Tokens** タブを開く。
2. **Create a team token** で次のように入れる。
   - Team: `owners`（Organization token は state を読み書きできないので使えない）
   - Description: `hcp-terraform-owners-team-token`。**必ず付ける**——無いと legacy token になり、team に1つしか
     持てず、作り直すと前のものが無効になる。
   - Expiration: 付ける
3. 値は作成時の1回しか表示されない。AI が示すコマンドのプロンプトに貼るまで、画面を閉じない。

## 古い token を消す

AI から「新しい token で通った」と聞いたら、同じ Team Tokens タブで新しいもの以外を消す（期限切れのものは
Filters で expired を選ぶと見つかる）。
