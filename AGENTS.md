# AGENTS.md

boykush の個人アプリケーションを載せる Kubernetes 基盤の IaC リポジトリ。DOKS クラスタを Terraform（`digitalocean/digitalocean` provider）で、その上のアプリケーションを Argo CD で管理する。手順は一度きりのものも含めて skill（`.apm/skills/`）を、個々のファイルの制約とその理由はそのファイルのコメントを見る。ここに書くのは、どれか1つのファイルには収まらないもの——横断する禁止、踏んだ失敗、他の repo との契約——だけ。

## レイアウト

- `terraform/` — クラスタ本体と、その外側の Cloudflare（公開経路・Access・R2）と AWS（資格情報）。root module は1つだけで、環境の分岐も tfvars も無い。`variables.tf` の default がそのまま live の設定。
- `argocd/` — Argo CD 本体 + Image Updater。kustomize の remote base を tag で固定している。
- `applications/` — アプリごとに `<name>.yaml`（Argo CD の Application）と `<name>/`（その manifest）を並べる。イメージのビルドは各アプリの repo が行い、ここにはその成果物を指す manifest だけが載る。

## Toolchain

- provider は `.terraform.lock.hcl` で固定（**commit する**）。`versions.tf` の `~> 2.0` は緩いので、実際に使う version を決めているのは lock file。更新は **全 platform を明示**して行う:
  ```sh
  mise exec -- terraform providers lock \
    -platform=linux_amd64 -platform=linux_arm64 -platform=darwin_arm64 -platform=darwin_amd64
  ```

## Backend / 認証

- **state のバケットを Terraform の resource にしない**。作るのも、どの role が読み書きできるかを決めるのも `mise run tf:state-bucket`（バケットポリシー）。role の policy に置くと、その policy を壊した apply が state への入口ごと失う。
- **state には資格情報が入っている**（tunnel token・クラスタの kubeconfig・Access の client secret）。手元に落とさず、バケットを読める role を増やさない。
- provider の認証は `DIGITALOCEAN_ACCESS_TOKEN`。provider が優先して読むのは `DIGITALOCEAN_TOKEN` だが、doctl が読むのは `DIGITALOCEAN_ACCESS_TOKEN` だけなので、1変数で両方賄えるこちらに寄せている。
- **`mise.toml` の `[env]` に手元専用の値を置けない**。shim が実行時に `[env]` を適用するので CI にも届く（`mise-action` の `env: false` でも回り込む）。`add_shims_to_path: false` で shim を外すと今度は tool が PATH から消えて `exit 127`——`export_path` だけでは raw のバイナリは載らない。
- **信頼を壊す変更はローカル apply でしか直せない**。role を作るのは Terraform 自身で、CI はその role で動くため。直すときは `-target` で role に絞る（skill `recover-ci-role`）。root module が1つなので、素の apply は state 全体を refresh し、DO と Cloudflare の認証情報まで要求する。

## ワークフロー

- **ローカル apply はしない**。唯一の例外が、CI の role を直すとき。
- **一度きりの操作も、手元ではなく一時 workflow で行う**。`workflow_dispatch` だけで起動するものを merge して動かし、済んだら消す（前例は `tunnel-import.yml`、`e924c33` で削除）。
- **workflow には `permissions:` を書く**。owner 全体の既定が read に絞られている（github-management が配っている）ので、書かないと write が要る step だけが落ちる。
- 残作業・TODO は **Issue で管理する**。README にも skill にも、作業項目のリストは置かない。
- **repo は public だが、識別子は伏せない**。`sensitive` を付けるのは資格情報と個人情報だけ。UUID・account ID・endpoint のような識別子は、token が無ければ何も開けない。そのうえ `sensitive` が隠すのは差分と output の値だけで、resource の id は plan / apply の出力にそのまま出るので、付けても隠したことにならない。

## DOKS の勘所

- **version と auto_upgrade**: patch は DO が上げ、Terraform は追従するだけ（`terraform/main.tf` のコメント）。minor を上げる操作は `kubernetes_version_prefix` の編集。
- **新規作成できるのは最新3 minor だけ**（窓を過ぎた version は既存クラスタは動き続けるが新規作成不可）。今の窓は `doctl kubernetes options versions` で見る。
- **置換系の変更に注意**: VPC の `ip_range` は作成後変更不可（変えると VPC 置換 → クラスタも置換）。cluster の `region` / node pool の `name` も同様。
- **pod から AWS へは federation できない**。ServiceAccount token の issuer がクラスタ内の名前（`kubernetes.default.svc.cluster.local`）で、DOKS では変えられず、AWS から検証できない。External Secrets Operator が role ではなく access key で動いているのはこのため。
- `prevent_destroy` は**あえて付けていない**。中身は GitOps で作り直せるので、使わない期間に `terraform destroy` で課金を止められる方を優先した。ただし**素の destroy はしない**。root module が1つなので KMS の鍵まで消え、GitHub App の鍵を失う。止めるときは `-target=digitalocean_kubernetes_cluster.this` で絞る。

## Argo CD

- **version の固定**: `argocd/kustomization.yaml` の remote base の `?ref=` が version。上げるときはそこを書き換える（Image Updater も同様に `argocd/image-updater/`）。
- **argocd-server に届く経路を広げない**。anonymous を admin にしてあり、Argo CD 自身のログインは無い。鍵は外からの Access（`terraform/access.tf`）と、クラスタ内で cloudflared 以外を止める NetworkPolicy（`argocd/kustomization.yaml`）だけで、どちらかを緩めると届いた相手がそのまま admin になる。

## MCP サーバー（`applications/remote-mcp-server/`）

- **公開は無認証**: `scraps mcp serve --http` は認証も TLS も持たない（公式にも "not meant to be exposed to a network"）。それでもインターネットに出しているのは、wiki の内容が元から公開で MCP 側が読み取り専用だから——前段の認証は**あえて置いていない**判断。絞るなら Cloudflare の rate limit / Access を被せる側で、manifest は触らない。adr も同じ理由で無認証——boykush/adr は public で、adi の MCP も認証を持たない読み取り専用。
- **livt-mcp は owner 以外も業務の PC から使う**ので、呼び出し側の言葉を受け取らず、残さない。出すのは引数の無い tool だけで、route の `mcpAuthorization` が名指しする。リソースの読み取りは拒否したうえで、URI がログと trace に残らないよう `frontendPolicies` の `filter` で落とす。引数を取る tool を足すなら、その値がどこに残るかを先に確かめる。
- **非公開の MCP（agentgateway の route に `jwtAuth` が付いているもの）は、その `jwtAuth` を外さない**。Access は発行するだけで、検証するのは agentgateway——tunnel から来たことを信用しないので、Access を通らないクラスタ内の呼び出しもここで落ちる。サーバーにログインは無く、鍵はこの `jwtAuth` と、agentgateway 以外を止める各サーバーの NetworkPolicy だけ（Backstage は Access を通った cloudflared も通す）。どちらかを緩めると、その MCP が出す中身がそのまま読める。
- **非公開の MCP を足すときは、Access application `mcp` の `destinations` に載せる**（`terraform/access.tf`）。別の application を作ると AUD tag が別になり、agentgateway の `audiences` と合わなくなる。
- **CI からの入口（`<name>-mcp-ci.<ドメイン>`）は Access の外に居る**。workflow はログインできないので、GitHub が run に発行する OIDC token を agentgateway が直に検証する。誰を通すかは route の `authorization` が名指しする repo だけで決まるので、`repository_owner` のような広い条件に替えない。全 repo から呼ばれる reusable workflow（ai-review）は、repo の代わりにその workflow を `job_workflow_ref` で名指しし、owner も併せて絞る——public な workflow は誰の repo からでも呼べる。
- **Access の `oauth_configuration` を変えたら数分待つ**。反映されるまで metadata に `registration_endpoint` が載らず、クライアントは `does not support dynamic client registration` で落ちる。
- **Cloudflare 側の HTTP Host Header 書き換えは使わない**。Deployment が渡す `--allowed-host` が入った時点で不要になった、一時期の回避策。
- **公開ホスト名は `<name>-mcp.<ドメイン>`**。エンドポイントのパスはどのサーバーも `/mcp` 固定なので、サーバーを区別できるのはホスト名だけ。総称の `mcp.<ドメイン>` を1つ目に取らせると2つ目で詰まる。2階層（`<name>.mcp.<ドメイン>`）は Cloudflare の Universal SSL が覆わない。
- **tunnel の先は agentgateway で、サーバーではない**。agentgateway は後ろへ送るとき Host をクラスタ内の Service 名にするので、Host を検証するサーバー（scraps）はその名前も許可しておく——無いと 403 になる。
- **agentgateway の 1 route には 1 サーバー**。複数を束ねると tool 名にサーバー名が前置され、クライアントから見える tool 名が変わる。
- **公開ホスト名は public repo の manifest に載る**。ドメインを git の外に置く方針より、回避策を消して契約を1箇所に書く方を取った結果。

## External Secrets（`applications/external-secrets/`）

- **`argocd/` に `ExternalSecret` を置かない**。bootstrap の `kubectl apply -k argocd` は operator より先に走るので、CRD が無くて落ちる。namespace `argocd` 向けのものは `applications/external-secrets/` に置く。
- **access key を Terraform の resource にしない**。`aws_iam_access_key` は secret を state に載せる。作るのは `mise run external-secrets:key` で、Terraform が持つのは user と権限だけ。
- **operator の鍵の parameter を `cluster_secrets_parameter_path` の下に置かない**。鍵が自分自身を読めるようになり、cluster の中から鍵を取り出せる経路が1つ増える。

## Cloudflare Tunnel（`applications/cloudflared/`）

- **NodePort は採らなかった**。DOKS の管理 firewall が自動で全開放し送信元 IP で絞れないので、TLS の無い無認証エンドポイントの置き場所にならない。
- **アプリを増やすと2箇所**: `applications/` の manifest（scraps なら `--allowed-host` に公開ホスト名）と `terraform/variables.tf` の `tunnel_routes`。Terraform は manifest を読めないので、ホスト名はどうしても両方に書く。MCP サーバーはもう1箇所、agentgateway の route（`applications/agentgateway/config.yaml`）にも書く。
- **Access で守るホスト名は、その application を `terraform/cloudflare.tf` の `depends_on` にも載せる**。載せないと、初回の apply で route が Access より先に開きうる。

## Backstage（`applications/backstage/`）

- **catalog の entity は、どれも各 repo の `catalog-info.yaml` から来る**（この repo の分は repo の root）。Backstage が GitHub Discovery で main から読む。どの repo にも属さないもの（User・System・GitHub App の台帳・共有の Resource）は github-management の `catalog/` にあり、その root の `catalog-info.yaml` の Location から辿る。書き方の決まりは skill `catalog-entity`（backstage-app の plugin `catalog-remote-mcp`）が持つ。
- **kind を許すのは `app-config.yaml` の `catalog.rules`**。image の既定を置き換えるので、既定の kind も書き直してある。User は github-management の場所からだけ許す。1 entity でも弾かれると、そのファイルの location ごと落ちる。
- **画面の設定（Home のリンク集・Catalog Graph）はこの repo の `app-config.yaml` が持つ**。`app.extensions` は配列なので、重ねると丸ごと置き換わる——どこか別の app-config に1つでも書くと、どちらかが消える。
- **boykush-repo-reader App の権限を足さない**。鍵は Backstage の中にあり（取り出せる形）、App は owner の全 repo に install してある。足した権限は、そのまま全 repo に対する Backstage の権限になる。

## テレメトリー（`applications/otel-collector/`・`applications/jaeger/`）

- **workload に教える送り先は Collector だけ**。後段（今は Jaeger）の名前を workload の manifest やアプリの repo に書かない。後段を替えるときに触るのを Collector の `exporters` 1箇所にするための分離で、Jaeger 側の NetworkPolicy が Collector 以外からの書き込みを落として守っている。
- **Jaeger の query のポートに届く経路を広げない**。UI・query API・MCP が同じポートに居て、Jaeger にログインは無い。入れるのは Access（`terraform/access.tf`）を通った cloudflared と、token を検証した agentgateway（MCP の path だけを出す）の2つで、NetworkPolicy（`applications/jaeger/networkpolicy.yaml`）がそれ以外を止める。span には MCP の呼び出し元が訊いた内容が載りうる。

## AWS の認証情報（`terraform/aws.tf`）

- **AWS に置くのは、organization secret が無いから**。`boykush` は User アカウントなので、repo secret だと同じ資格情報を repo の数だけ置いて入れ替えることになる。各 repo の workflow は run の OIDC で読み、GitHub に長命な秘密は残らない。ただし run 中は runner に値が載るので、run 中に漏れるリスクは repo secret と変わらない。
- **資格情報は `/secrets/<発行元>/<名前>` に置く**。名前は読む側ではなく資格情報（権限の束）で付ける。CI も手元も同じ parameter を読むので、パスに `ci` のような読む側の名前を入れない。誰が読めるかは `local.terraform_secrets` と `var.secret_readers` の role が持ち、workflow は `mise run secret:export` で読む。
- **トークンは Terraform の resource にしない**。`aws_ssm_parameter` は refresh で値を読み戻すので、resource にすると state に平文が載る。Terraform が持つのは OIDC provider・role・権限だけで、parameter への書き込みは `mise run claude:token` が担う。`terraform plan` には parameter が存在するかどうかも出ない——空なら composite action が実行時に落ちる。
- **トークンに改行を混ぜない**。`::add-mask::` は行単位に効くので、改行が残ると**2行目が public repo のログに出る**——一度踏んだ。`mise run claude:token` が空白を落とすのはこのため。
- **repo を足す操作は `claude_code_repositories` に1行**。trust policy の `sub` がそこから組まれる（`repo:<owner>/<repo>:*`）。`repo:<owner>/*` に広げてはいけない——以後その owner が作る repo すべてがトークンを読めるようになる。
- **`sub` クレームは repo の作成時期で形式が違う**。2026-07-15 以降に作られた repo は ID 入り（`repo:<owner>@<owner_id>/<repo>@<repo_id>:...`）、それ以前は名前だけで opt-in 待ち。`local.claude_code_subjects` / `local.this_repository_subjects` / `local.github_app_subjects` が両形式を並べているのはこのため。**片方に削ってはいけない**——`claude_code_repositories` には両形式の repo が実際に混在している。
- **`local.account_id` は使えない**。`cloudflare.tf` が同名の local を持っている（Cloudflare の account id）。AWS 側は `local.aws_account_id`。この repo 自身の `sub` は `local.this_repository_subjects`——terraform の role と External Secrets Credential の role が共有する。
- **GitHub App の private key も Terraform には通さない**。`key_material_base64` を渡すと state に載るので、Terraform が作るのは material の無い空の key（origin EXTERNAL、`PendingImport`）と role だけ。中身は `mise run app:key-import` が CLI で入れる。**material は key ごとに1度きり**なので、鍵を替えるなら `-replace` で key を作り直す（alias が向き先を吸収するので repo 側は無変更）。
- **App の名前は GitHub 上の名前に揃える**。`github_apps` の `name`、そこから決まる KMS の alias と role、workflow の `app`、catalog の entity のどれにも、GitHub 上の名前を `boykush-` も含めてそのまま使う。Parameter Store の鍵と同じで、発行元に登録した名前が正になる。縮めたり足したりした呼び名を作ると、bot の名義から鍵や role を辿れない。
- **role は App ごとに分ける**。`kms:Sign` を1つの role にまとめると、renovate-runner の run が全 repo を管理する App として署名できてしまう。App と repo の対応は `var.github_apps` だけが持つ。
- **CI に `kms:Sign` / `kms:ImportKeyMaterial` / `kms:PutKeyPolicy` を足さない**。`github-actions-terraform` は key を作れるが使えない、というのがこの構成の要で、どれか1つ足すと成立しなくなる。
- **CI の policy は、これから作る role を文字列で名指しする**。resource の ARN を読むと policy が role の後ろに並び、作る権限が作った後に来る。role 名を `local.github_app_role_names` に置いて policy と resource の両方がそれを使い、`depends_on = [aws_iam_role_policy.terraform]` で更新を先に走らせている——**これがあるからローカル apply が要らない**。KMS の key は ARN を先に書けないので `key/*` と `alias/*` で絞る。
- **Claude のトークンを WIF に置き換えない**。[Claude 自身の WIF](https://platform.claude.com/docs/en/manage-claude/workload-identity-federation) は API の課金になる。Max に付く月 $100 の API クレジットは使えるが、`claude-code-action` の実行は対象外。サブスクのトークンを受け付けない gh-aw だけが WIF を使う（下の節）。

## Anthropic（`terraform/anthropic.tf`）

- **CI が apply に使うルール（`org:admin`）だけは Console で作る**。API からは作れない。ID は `terraform/variables.tf` と `.github/workflows/terraform.yml` の両方にあるので、作り直したら両方を替える。その裏の issuer も Console の管理で、Terraform では読むだけ。
- **このルールは PR の plan も通す**。main に絞ると plan が落ちる。代わりに、この repo に branch を push できる人は Console 組織の管理者と同じことができる（AWS の role と同じ範囲）。
- **ルールは `sub` ではなく claim で絞る**。`repository_id` と `workflow_ref` を使い、呼ばせる workflow まで名指しする。
- **workspace は用途ごとに分ける**。支出の上限は Console で付ける——API での設定は申請制の preview。
