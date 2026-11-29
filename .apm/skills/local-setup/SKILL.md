---
name: local-setup
description: このリポジトリを手元で触れるようにする（toolchain、HCP の backend、kubectl）。「terraform init が通らない」「kubectl が繋がらない」「新しいマシンで始める」ときに使う。
---

# 手元の環境を作る

toolchain は `mise.toml` が固定している。個々を固定した理由はそのコメント。

```sh
mise install
mise run tf:login       # HCP の backend。ブラウザで token を発行して貼る（マシンごとに1回）
```

`terraform plan` まで手元で回すなら、provider の認証情報が要る。普段は PR の plan（CI）で足りる。

```sh
mise exec -- aws login                          # DO の token は Parameter Store から読む。doctl も同じ変数を見る
export DIGITALOCEAN_ACCESS_TOKEN="$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 \
  --name /secrets/digitalocean/cluster --query Parameter.Value --output text)"
export CLOUDFLARE_API_TOKEN="$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 \
  --name /secrets/cloudflare/edge --query Parameter.Value --output text)"
export TF_VAR_access_owner_email="$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 \
  --name /secrets/owner/email --query Parameter.Value --output text)"
export TF_VAR_access_github_client_secret="$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 \
  --name /secrets/github/access-login --query Parameter.Value --output text)"
mise exec -- terraform -chdir=terraform init
mise exec -- terraform -chdir=terraform plan
```

- `terraform fmt` は認証が要らない。
- **`apply` は手元で実行しない**（AGENTS.md の「ワークフロー」）。
- kubeconfig は `mise run k8s:kubeconfig`（`aws login` 済みで）。context 名は `do-sgp1-boykush-cluster`。1 日で切れるので、切れたら流し直す。
- 手元に DO の token を持たない（`doctl auth init` はしない）。DO の token は Parameter Store の 1 本だけ。
