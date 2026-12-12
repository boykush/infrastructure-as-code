---
name: rotate-credential
description: 資格情報を入れる・入れ替える。Claude Code のトークン、CI の token（DO・Cloudflare・HCP）、クラスタの Secret に入る値（tunnel token・R2 token・Image Updater の App）、External Secrets Operator の access key、Access の GitHub ログイン。「トークンの期限が切れる」「漏れたかもしれない」「Secret を入れる」「tunnel を作り直した」「CreateContainerConfigError」ときに使う。
---

# 資格情報を入れる・入れ替える

## 前提

- 値の発行（GUI・`claude setup-token`）だけは人間に頼む。それ以外はここに沿って進める。期限が来るたびに発行し直すのは下の表のもの。期限の日付は各コンソールが表示しているので、どこにも書かない。

  | 値 | 発行する場所 | 置き場 | 要る権限 |
  | --- | --- | --- | --- |
  | Claude Code のトークン | 鍵ごとの TechDocs（下の「Parameter Store の鍵」） | Parameter Store | — |
  | DO の PAT | 鍵ごとの TechDocs（下の「Parameter Store の鍵」） | Parameter Store（`/secrets/digitalocean/cluster`） | 鍵ごとの TechDocs |
  | Cloudflare の API token | 鍵ごとの TechDocs（下の「Parameter Store の鍵」） | Parameter Store（`/secrets/cloudflare/edge`） | 鍵ごとの TechDocs |
  | HCP Terraform の API token（github-management だけ） | 鍵ごとの TechDocs（下の「Parameter Store の鍵」） | Parameter Store（`/secrets/hcp-terraform/owners`） | — |
  | finlake の R2 token | 鍵ごとの TechDocs（下の「Parameter Store の鍵」） | Parameter Store | 鍵ごとの TechDocs |

- 期限の無いもの（GitHub App の鍵、Access のログインに使う OAuth App の Client secret、tunnel token、External Secrets Operator の access key）は、漏れたときと元を作り直したときだけ入れ替える。
- AWS に書くものは、先に `mise exec -- aws login` を頼む（ブラウザが開いてパスキーで通る）。`mise exec -- aws sts get-caller-identity` が account id を返せば通っている。
- **値を Terraform に通さない**（state に平文が載る）。書くのは mise の task だけ。
- 値を端末に出さない。`secret:write` は貼ると `*` だけが出て Enter で確定、`cluster:secret` は stdin に貼って Ctrl-D。
- **人が値を貼るあいだ、その端末を読まない**（`read_terminal` など）。貼った値がそのまま読み込まれる——一度踏んだ。

## クラスタの Secret に値を入れる

値は Parameter Store に書き、External Secrets Operator がクラスタの Secret に同期する。**どの parameter がどの Secret になるかは、使う app の隣の `ExternalSecret` が持つ。**

```sh
mise run cluster:secret <namespace> <secret> <key>   # 値を貼って Ctrl-D
```

- 反映は `ExternalSecret` の `refreshInterval` ごと。Secret を env で読む Pod は、再起動するまで古い値のまま動く（`kubectl -n <ns> rollout restart deployment/<name>`）。
- Secret ができるまで、それを読む Pod は `CreateContainerConfigError` で止まる。
- Secret を増やすときは、app の directory に `ExternalSecret` を足し、同じ名前の parameter を書く。operator が読めるのは `terraform/variables.tf` の `cluster_secrets_parameter_path` の下だけ。

## Parameter Store の鍵

parameter は1件ずつ catalog の Resource（type `ssm-parameter`。パスは annotation `boykush.github.io/ssm-parameter-path`）になっている。人が GUI で操作する部分（発行する画面・付ける名前と権限・古い値の削除）がある鍵だけ、その Resource の TechDocs（`parameters/<パスの先頭の / を除いたもの>/docs/index.md`）が持つ。人にはそのページを渡し、値が出たら下のコマンドを示す。CLI で済む部分はここだけが持ち、TechDocs に書かない。

- 値を書くコマンドは、**main の checkout で**流してもらう。worktree の中の端末からは `aws login` の認証情報が見えず、`NoCredentials` で落ちる。パイプの先の `gh secret set` などは、前が落ちても空の値で成功するので、`tok=$(...) && printf %s "$tok" | ...` の形にする。
- 書けたかは version だけで確かめ、値は出さない: `mise exec -- aws ssm get-parameter --region ap-northeast-1 --name <パス> --query 'Parameter.{Version:Version,LastModified:LastModifiedDate}'`。
- Parameter Store は上書きしても前の version を履歴に残す（parameter ごとに 100 件まで）。
- parameter を増やす・消すときは、`catalog-info.yaml` の Resource も足す・消す。GUI の操作があれば `parameters/` の TechDocs も。

| parameter | 書く | その後 | 確かめる |
| --- | --- | --- | --- |
| `/secrets/hcp-terraform/owners` | `mise run secret:write hcp-terraform/owners` | — | 下の「HCP の token が有効か」。github-management の PR の Terraform を re-run し、`terraform init` と plan が通る |
| `/secrets/digitalocean/cluster` | `mise run secret:write digitalocean/cluster` | — | 下の「DO の token が有効か」。PR の Terraform を re-run して plan が通り、`gh workflow run node-pool-status.yml` が通る。夜間の Park / Resume の次の run も見る——切れていると Resume が落ち、クラスタが朝に戻らない |
| `/secrets/cloudflare/edge` | `mise run secret:write cloudflare/edge` | — | PR の Terraform を re-run し、plan が `data.cloudflare_zones.this` の 403 で止まらない |
| `/secrets/github/access-login` | `mise run secret:write github/access-login` | 値が変わっていれば、PR の plan に `cloudflare_zero_trust_access_identity_provider.github` の差分が出る。merge 後の apply で Cloudflare に届いたら、Access の内側（Backstage など）に GitHub でログインできるかを人に確かめてもらい、通ったら古い secret を消してもらう | 次の PR の plan が通る |
| `/secrets/owner/email` | `mise run secret:write owner/email` | — | 次の PR の plan が通り、`cloudflare_zero_trust_access_policy.owner` に差分が出ない（値を替えたときは出る） |
| `/claude-code/oauth-token` | `mise run claude:token` | — | version が上がる。経路全体は、ai-review を入れた repo の次の PR の review で分かる |
| `…/image-updater-git-creds/githubAppID`・`githubAppInstallationID` | `echo <値> \| mise run cluster:secret argocd image-updater-git-creds <key>` | — | 鍵と同じ |
| `…/image-updater-git-creds/githubAppPrivateKey` | `mise run cluster:secret argocd image-updater-git-creds githubAppPrivateKey < <pem>` | 手元の PEM を消してもらう | image を更新した後、`argocd-image-updater` 名義の commit が main に積まれる。`kubectl -n argocd logs deployment/argocd-image-updater-controller --since=1h \| grep -i creds` に `could not get creds for repo` が出ない |
| `…/backstage-github-app/privateKey` | `mise run cluster:secret backstage backstage-github-app privateKey < <pem>` | `kubectl -n backstage rollout restart deployment/backstage`、手元の PEM を消してもらう | repo の `catalog-info.yaml` の変更が数分で catalog に出る。鍵が古いと Discovery が 401 |
| `…/cloudflared-tunnel-token/token` | `mise exec -- terraform -chdir=terraform output -raw tunnel_token \| mise run cluster:secret cloudflared cloudflared-tunnel-token token`（`aws login` と `terraform init` 済みで） | `kubectl -n cloudflared rollout restart deployment/cloudflared` | 公開しているホスト名が開く。tunnel を作り直したときだけ変わる |
| `…/finlake-r2-sync/FINLAKE_S3_ACCESS_KEY_ID`・`FINLAKE_S3_SECRET_ACCESS_KEY`・`FINLAKE_S3_ENDPOINT` | `mise run cluster:secret finlake finlake-r2-sync <key>`（key ごとに） | `refreshInterval` を待って `kubectl -n finlake rollout restart deployment/mcp` | `mcp` が新しい Pod で動き、skill `run-finlake-sync` の sync が通る。通ったら古い token を消してもらう |
| `/external-secrets/access-key-id`・`secret-access-key` | `mise run external-secrets:key`（古い鍵を消して作り、2 つに書く。値は端末を通らない） | `gh workflow run external-secrets-credential.yml`（cluster を作り直しただけならこれだけ） | workflow が通り、`kubectl get externalsecret -A` がどれも `SecretSynced`。IAM user `external-secrets` の access key が 1 本だけ |

### HCP の token が有効か

値を出さずに HCP へ直接聞く。`format-ok` と `hcp=200` なら有効、`hcp=401` なら HCP 側で消えているか無効。

```sh
tok=$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 --name /secrets/hcp-terraform/owners --query Parameter.Value --output text) && { case "$tok" in *.atlasv1.*) echo format-ok;; *) echo format-ng;; esac; curl -s -o /dev/null -w 'hcp=%{http_code}\n' -H "Authorization: Bearer $tok" https://app.terraform.io/api/v2/organizations/boykush; }; unset tok
```

### DO の token が有効か

値を出さずに DO へ直接聞く。`do=200` なら有効、`do=401` なら DO 側で消えているか無効。

```sh
tok=$(mise exec -- aws ssm get-parameter --with-decryption --region ap-northeast-1 --name /secrets/digitalocean/cluster --query Parameter.Value --output text) && curl -s -o /dev/null -w 'do=%{http_code}\n' -H "Authorization: Bearer $tok" https://api.digitalocean.com/v2/account; unset tok
```

- HCP の token が切れると、github-management の Terraform の job が `terraform init` の `Failed to read organization "boykush" at host app.terraform.io` … `unauthorized` で止まる。
- External Secrets Operator の access key は、AWS に残る唯一の長命な鍵。workflow が届けるまで operator は同期できないが、cluster にある Secret は残るので、止まるのは更新だけ。
- Image Updater の App は **PAT で代えられない**——main の ruleset（`boykush/github-management` が張る）を bypass できるのは GitHub App だけで、App の id は github-management の ruleset module の bypass actor にも載っている必要がある。App に要る権限は Contents: write、install 先はこの repo だけ。
- `githubAppID` は **App ID（数値）**。Image Updater は base 10 で parse するので、Client ID（`Iv` で始まる）を入れると `invalid value in field githubAppID` で落ちる。
- Image Updater と Backstage の App の鍵は KMS に入らない（どちらも cluster の中で自分で JWT に署名する）。**PEM は GitHub にも置かない。**

## CI の token（DO・Cloudflare・HCP）

人間に頼む：鍵ごとの TechDocs に沿って発行し直してもらう。3 本とも Parameter Store にある（上の「Parameter Store の鍵」）。どの workflow が読めるかは `terraform/aws.tf` の `local.terraform_secrets` と `var.secret_readers` が持つ。

- Cloudflare は、既存の token の期限を Edit で延ばすだけなら値は変わらない。その場合は parameter を触らず、次の plan が通るかで確かめる。
- 入れた後、PR の `terraform plan` が通ることを確かめる。

## Access の GitHub ログイン

`terraform/access.tf` の Access application は、owner の OAuth App で GitHub ログインする。GitHub には OAuth App を作る API が無いので、人間に頼む。

- OAuth App の作り方・secret の足し方と消し方は、`/secrets/github/access-login` の TechDocs が持つ。Client ID は `terraform/access.tf` に書き、Client secret は Parameter Store（上の「Parameter Store の鍵」）。
- 通すメールアドレスは `/secrets/owner/email`（public repo に置かない）。照合相手の確かめ方はその TechDocs にある。
