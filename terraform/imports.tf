# Rebuilds the state HCP Terraform took down with it: every resource here is
# live, and is looked up by name so that no id is copied by hand. A lookup that
# finds nothing fails the plan instead of creating a second one. Once applied
# these are no-ops, and the file can go.

data "digitalocean_vpc" "import" {
  name = "${var.cluster_name}-vpc"
}

import {
  to = digitalocean_vpc.this
  id = data.digitalocean_vpc.import.id
}

data "digitalocean_kubernetes_cluster" "import" {
  name = var.cluster_name
}

import {
  to = digitalocean_kubernetes_cluster.this
  id = data.digitalocean_kubernetes_cluster.import.id
}

data "cloudflare_zero_trust_tunnel_cloudflareds" "import" {
  account_id = local.account_id
  name       = var.cluster_name
  is_deleted = false
}

data "cloudflare_dns_records" "import" {
  zone_id = local.zone_id
  type    = "CNAME"
}

data "cloudflare_zero_trust_access_identity_providers" "import" {
  account_id = local.account_id
}

data "cloudflare_zero_trust_access_policies" "import" {
  account_id = local.account_id
}

data "cloudflare_zero_trust_access_applications" "import" {
  account_id = local.account_id
}

locals {
  import_tunnel_id = one(data.cloudflare_zero_trust_tunnel_cloudflareds.import.result).id

  import_dns_record_ids = { for record in data.cloudflare_dns_records.import.result : record.name => record.id }

  import_access_application_ids = { for app in data.cloudflare_zero_trust_access_applications.import.result : app.name => app.id... }
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared.this
  id = "${local.account_id}/${local.import_tunnel_id}"
}

import {
  to = cloudflare_zero_trust_tunnel_cloudflared_config.this
  id = "${local.account_id}/${local.import_tunnel_id}"
}

import {
  for_each = { for route in var.tunnel_routes : route.subdomain => route }
  to       = cloudflare_dns_record.tunnel[each.key]
  id       = "${local.zone_id}/${local.import_dns_record_ids["${each.key}.${var.domain}"]}"
}

import {
  to = cloudflare_zero_trust_access_identity_provider.github
  id = "accounts/${local.account_id}/${one([for idp in data.cloudflare_zero_trust_access_identity_providers.import.result : idp.id if idp.type == "github"])}"
}

import {
  to = cloudflare_zero_trust_access_policy.owner
  id = "${local.account_id}/${one([for policy in data.cloudflare_zero_trust_access_policies.import.result : policy.id if policy.name == "Owner"])}"
}

import {
  to = cloudflare_zero_trust_access_application.backstage
  id = "accounts/${local.account_id}/${one(local.import_access_application_ids["backstage"])}"
}

import {
  to = cloudflare_zero_trust_access_application.argocd
  id = "accounts/${local.account_id}/${one(local.import_access_application_ids["argocd"])}"
}

import {
  to = cloudflare_zero_trust_access_application.jaeger
  id = "accounts/${local.account_id}/${one(local.import_access_application_ids["jaeger"])}"
}

import {
  to = cloudflare_zero_trust_access_application.opencost
  id = "accounts/${local.account_id}/${one(local.import_access_application_ids["opencost"])}"
}

import {
  to = cloudflare_zero_trust_access_application.mcp
  id = "accounts/${local.account_id}/${one(local.import_access_application_ids["mcp"])}"
}

import {
  to = cloudflare_r2_bucket.finlake
  id = "${local.account_id}/finlake/default"
}

import {
  to = aws_iam_openid_connect_provider.github
  id = "arn:aws:iam::${local.aws_account_id}:oidc-provider/token.actions.githubusercontent.com"
}

import {
  to = aws_iam_role.claude_code
  id = "github-actions-claude-code"
}

import {
  to = aws_iam_role_policy.claude_code
  id = "github-actions-claude-code:read-claude-code-token"
}

import {
  to = aws_iam_role.terraform
  id = "github-actions-terraform"
}

import {
  to = aws_iam_role_policy.terraform
  id = "github-actions-terraform:manage-github-actions-identities"
}

# A key made anew would sit empty until a person imports the app's PEM again.
data "aws_kms_alias" "import" {
  for_each = local.github_app_role_names

  name = "alias/github-app-${each.key}"
}

import {
  for_each = local.github_app_role_names
  to       = aws_kms_external_key.github_app[each.key]
  id       = data.aws_kms_alias.import[each.key].target_key_id
}

import {
  for_each = local.github_app_role_names
  to       = aws_kms_alias.github_app[each.key]
  id       = "alias/github-app-${each.key}"
}

import {
  for_each = local.github_app_role_names
  to       = aws_iam_role.github_app[each.key]
  id       = each.value
}

import {
  for_each = local.github_app_role_names
  to       = aws_iam_role_policy.github_app[each.key]
  id       = "${each.value}:sign-github-app-jwt"
}

import {
  to = aws_iam_user.external_secrets
  id = local.external_secrets_user_name
}

import {
  to = aws_iam_user_policy.external_secrets
  id = "${local.external_secrets_user_name}:read-cluster-secrets"
}

import {
  to = aws_iam_role.external_secrets_credential
  id = local.external_secrets_role_name
}

import {
  to = aws_iam_role_policy.external_secrets_credential
  id = "${local.external_secrets_role_name}:read-external-secrets-credential"
}

import {
  to = aws_budgets_budget.monthly
  id = "${local.aws_account_id}:${local.budget_name}"
}

import {
  for_each = local.secret_role_names
  to       = aws_iam_role.secrets[each.key]
  id       = each.value
}

import {
  for_each = local.secret_role_names
  to       = aws_iam_role_policy.secrets[each.key]
  id       = "${each.value}:read-secrets"
}
