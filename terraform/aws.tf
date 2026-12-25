# What AWS holds is the credentials this owner's workflows would otherwise keep
# in repository secrets, and the trust that lets a repository reach its own with
# the OIDC identity of the run. The account has no other workload.

data "aws_caller_identity" "current" {}

locals {
  aws_account_id = data.aws_caller_identity.current.account_id

  # This repository, as GitHub spells it in the sub claim. Nothing in Terraform
  # knows the repository it is checked out from, so it is written out.
  terraform_repository = "infrastructure-as-code"

  claude_code_parameter_arn = "arn:aws:ssm:${var.aws_region}:${local.aws_account_id}:parameter${var.claude_code_parameter_name}"

  # A secret is one parameter, named after what issued it and the permissions it
  # carries, not after who reads it: CI and a workstation alike read the same
  # parameter. Who may read which is declared below, per role.
  secret_arn = "arn:aws:ssm:${var.aws_region}:${local.aws_account_id}:parameter${var.secrets_parameter_path}"

  # What this repository's Terraform runs with, read by the role it applies with.
  terraform_secrets = [
    "digitalocean/cluster",
    "cloudflare/edge",
    "github/access-login",
    "owner/email",
  ]

  # One parameter per repository, named after it.
  anthropic_ids_parameter_path = "/anthropic"
  anthropic_ids_parameters_arn = "arn:aws:ssm:${var.aws_region}:${local.aws_account_id}:parameter${local.anthropic_ids_parameter_path}/*"

  # Both are paths, so what a policy names is everything under them.
  cluster_secrets_parameters_arn             = "arn:aws:ssm:${var.aws_region}:${local.aws_account_id}:parameter${var.cluster_secrets_parameter_path}/*"
  external_secrets_credential_parameters_arn = "arn:aws:ssm:${var.aws_region}:${local.aws_account_id}:parameter${var.external_secrets_credential_parameter_path}/*"

  # The roles below are named here rather than read off the resources, because
  # the policy CI applies with has to name them before they exist — see the
  # ordering note there. Same construction as the parameter ARNs above.
  anthropic_ids_role_name    = "github-actions-anthropic-ids"
  external_secrets_role_name = "github-actions-external-secrets"
  external_secrets_user_name = "external-secrets"
  budget_name                = "monthly"
  github_app_role_names      = { for app in var.github_apps : app.name => "github-actions-github-app-${app.name}" }
  secret_role_names          = { for name, reader in var.secret_readers : name => "github-actions-secrets-${name}" }

  # GitHub puts immutable ids in the sub claim for repositories created after
  # 2026-07-15, and for older ones once they opt in. Both spellings are listed
  # so a repository's age, and any later opt-in, never breaks the trust.
  claude_code_subjects = flatten([
    for repository in var.claude_code_repositories : [
      "repo:${var.github_owner}/${repository}:*",
      "repo:${var.github_owner}@${var.github_owner_id}/${repository}@*:*",
    ]
  ])

  this_repository_subjects = [
    "repo:${var.github_owner}/${local.terraform_repository}:*",
    "repo:${var.github_owner}@${var.github_owner_id}/${local.terraform_repository}@*:*",
  ]

  # What a trusted sub ends in after the repository. A run of main carries its
  # ref; one a pull request wakes carries :pull_request, and a push to any other
  # branch that branch's ref, so neither matches a main-only app.
  github_app_refs = { for app in var.github_apps : app.name => app.main_only ? "ref:refs/heads/main" : "*" }

  # Both spellings again, this time grouped by the app each repository may sign
  # as. A repository can appear under more than one app; the reverse — one role
  # over several apps — is what the grouping exists to prevent.
  github_apps_by_name = { for app in var.github_apps : app.name => app }

  # dependabot[bot]. An account id is never reused, unlike the name it carries.
  dependabot_actor_id = "49699333"

  github_app_subjects = {
    for app in var.github_apps : app.name => flatten([
      [for repository in app.repositories : [
        "repo:${var.github_owner}/${repository}:${local.github_app_refs[app.name]}",
        "repo:${var.github_owner}@${var.github_owner_id}/${repository}@*:${local.github_app_refs[app.name]}",
      ]],
      [for repository in app.main_repositories : [
        "repo:${var.github_owner}/${repository}:ref:refs/heads/main",
        "repo:${var.github_owner}@${var.github_owner_id}/${repository}@*:ref:refs/heads/main",
      ]],
    ])
  }
}

# One provider for all of GitHub Actions. The thumbprint is still required by
# the API but is no longer verified for this issuer, so the well-known value is
# pinned here rather than resolved from the certificate at plan time.
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}

# Trusts the repositories listed in claude_code_repositories and nothing else.
# A sub of repo:<owner>/* would hand the token to every repository the owner
# ever creates, including ones added by mistake.
data "aws_iam_policy_document" "claude_code_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.claude_code_subjects
    }
  }
}

# The parameter itself is deliberately not a resource here: the provider reads a
# SecureString back on every refresh, which would land the token in the state.
# It is written with the CLI instead — see the rotate-credential skill.
data "aws_iam_policy_document" "claude_code" {
  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [local.claude_code_parameter_arn]
  }
}

resource "aws_iam_role" "claude_code" {
  name               = "github-actions-claude-code"
  description        = "Read the Claude Code token from Parameter Store, for workflows in ${var.github_owner}'s repositories"
  assume_role_policy = data.aws_iam_policy_document.claude_code_trust.json
}

resource "aws_iam_role_policy" "claude_code" {
  name   = "read-claude-code-token"
  role   = aws_iam_role.claude_code.id
  policy = data.aws_iam_policy_document.claude_code.json
}

# A GitHub App private key never expires, so a copy in a repository secret mints
# installation tokens for as long as the app keeps that key. KMS takes the key
# GitHub generated (origin EXTERNAL) and never hands it back: what a workflow
# reaches is a signature over the app's JWT, and an IAM policy bounds that.
resource "aws_kms_external_key" "github_app" {
  for_each = { for app in var.github_apps : app.name => app }

  # CI runs as a role whose policy this same apply widens, so the widening has
  # to land first. Without this the graph is free to try the key beforehand,
  # and kms:CreateKey comes back AccessDenied.
  depends_on = [aws_iam_role_policy.terraform]

  description = "Private key of the ${each.key} GitHub App"

  # A GitHub App JWT is RS256, which fixes both of these.
  key_spec  = "RSA_2048"
  key_usage = "SIGN_VERIFY"

  # key_material_base64 is deliberately left out: handing the key to Terraform
  # would land it in the state, which is the copy this whole arrangement
  # removes. The key is PendingImport — and unusable — until the material is
  # imported with the CLI (`mise run app:key-import`), and enabled follows from
  # that import rather than from anything written here.

  # An imported key comes back without its spec, and the difference would
  # replace it, taking the material along. AWS never changes the spec of a key.
  lifecycle {
    ignore_changes = [key_spec]
  }
}

# Renamed to what GitHub calls them. Without these the keys would be replaced, and
# their material can be imported only once.
moved {
  from = aws_kms_external_key.github_app["renovate"]
  to   = aws_kms_external_key.github_app["boykush-renovate-app"]
}

moved {
  from = aws_kms_alias.renamed_github_app["renovate"]
  to   = aws_kms_alias.github_app["boykush-renovate-app"]
}

moved {
  from = aws_iam_role.renamed_github_app["renovate"]
  to   = aws_iam_role.github_app["boykush-renovate-app"]
}

moved {
  from = aws_iam_role_policy.renamed_github_app["renovate"]
  to   = aws_iam_role_policy.github_app["boykush-renovate-app"]
}

moved {
  from = aws_kms_external_key.github_app["pr-approver"]
  to   = aws_kms_external_key.github_app["boykush-pr-approver"]
}

moved {
  from = aws_kms_alias.renamed_github_app["pr-approver"]
  to   = aws_kms_alias.github_app["boykush-pr-approver"]
}

moved {
  from = aws_iam_role.renamed_github_app["pr-approver"]
  to   = aws_iam_role.github_app["boykush-pr-approver"]
}

moved {
  from = aws_iam_role_policy.renamed_github_app["pr-approver"]
  to   = aws_iam_role_policy.github_app["boykush-pr-approver"]
}

moved {
  from = aws_kms_external_key.github_app["repo-writer"]
  to   = aws_kms_external_key.github_app["boykush-repo-writer"]
}

moved {
  from = aws_kms_alias.renamed_github_app["repo-writer"]
  to   = aws_kms_alias.github_app["boykush-repo-writer"]
}

moved {
  from = aws_iam_role.renamed_github_app["repo-writer"]
  to   = aws_iam_role.github_app["boykush-repo-writer"]
}

moved {
  from = aws_iam_role_policy.renamed_github_app["repo-writer"]
  to   = aws_iam_role_policy.github_app["boykush-repo-writer"]
}

# Workflows name the key through its alias, so replacing the material — a new
# key, since KMS binds one import per key forever — leaves them untouched.
resource "aws_kms_alias" "github_app" {
  for_each = aws_kms_external_key.github_app

  # The resource id of an external key is the key id itself; there is no
  # key_id attribute on it, unlike aws_kms_key.
  name          = "alias/github-app-${each.key}"
  target_key_id = each.value.id
}

# One role per app. A single role over every key would let a run in
# renovate-runner sign as the app that administers every repository.
data "aws_iam_policy_document" "github_app_trust" {
  for_each = local.github_app_subjects

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = each.value
    }
  }

  # Any owned repository, since Dependabot reaches them all; what narrows it is who
  # woke the run and the one file of boykush/workflows it signs from.
  dynamic "statement" {
    for_each = local.github_apps_by_name[each.key].dependabot_workflow == null ? [] : [local.github_apps_by_name[each.key].dependabot_workflow]

    content {
      effect  = "Allow"
      actions = ["sts:AssumeRoleWithWebIdentity"]

      principals {
        type        = "Federated"
        identifiers = [aws_iam_openid_connect_provider.github.arn]
      }

      condition {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:aud"
        values   = ["sts.amazonaws.com"]
      }

      condition {
        test     = "StringLike"
        variable = "token.actions.githubusercontent.com:sub"
        values = [
          "repo:${var.github_owner}/*:pull_request",
          "repo:${var.github_owner}@${var.github_owner_id}/*:pull_request",
        ]
      }

      condition {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:repository_owner_id"
        values   = [tostring(var.github_owner_id)]
      }

      condition {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:actor_id"
        values   = [local.dependabot_actor_id]
      }

      # Any ref: callers pin a SHA, and the pin is github-management's, not the PR's.
      condition {
        test     = "StringLike"
        variable = "token.actions.githubusercontent.com:job_workflow_ref"
        values   = ["${var.github_owner}/workflows/${statement.value}@*"]
      }
    }
  }

  # Any owned repository, but only its main branch and only the one file there.
  dynamic "statement" {
    for_each = local.github_apps_by_name[each.key].main_workflow == null ? [] : [local.github_apps_by_name[each.key].main_workflow]

    content {
      effect  = "Allow"
      actions = ["sts:AssumeRoleWithWebIdentity"]

      principals {
        type        = "Federated"
        identifiers = [aws_iam_openid_connect_provider.github.arn]
      }

      condition {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:aud"
        values   = ["sts.amazonaws.com"]
      }

      condition {
        test     = "StringLike"
        variable = "token.actions.githubusercontent.com:sub"
        values = [
          "repo:${var.github_owner}/*:ref:refs/heads/main",
          "repo:${var.github_owner}@${var.github_owner_id}/*:ref:refs/heads/main",
        ]
      }

      condition {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:repository_owner_id"
        values   = [tostring(var.github_owner_id)]
      }

      condition {
        test     = "StringLike"
        variable = "token.actions.githubusercontent.com:job_workflow_ref"
        values   = ["${var.github_owner}/*/${statement.value}@refs/heads/main"]
      }
    }
  }
}

data "aws_iam_policy_document" "github_app" {
  for_each = aws_kms_external_key.github_app

  statement {
    effect    = "Allow"
    actions   = ["kms:Sign"]
    resources = [each.value.arn]

    # The algorithm a GitHub App JWT is signed with. Pinning it keeps the role
    # to that one use of the key rather than to signing in general.
    condition {
      test     = "StringEquals"
      variable = "kms:SigningAlgorithm"
      values   = ["RSASSA_PKCS1_V1_5_SHA_256"]
    }
  }
}

resource "aws_iam_role" "github_app" {
  for_each = local.github_app_subjects

  # Same ordering as the keys: iam:CreateRole on this ARN is granted by the
  # policy update in this apply.
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.github_app_role_names[each.key]
  description        = "Sign the ${each.key} GitHub App's JWT with its KMS key"
  assume_role_policy = data.aws_iam_policy_document.github_app_trust[each.key].json
}

resource "aws_iam_role_policy" "github_app" {
  for_each = aws_iam_role.github_app

  name   = "sign-github-app-jwt"
  role   = each.value.id
  policy = data.aws_iam_policy_document.github_app[each.key].json
}

# What External Secrets Operator reads Parameter Store as. A user with an access
# key, the one long-lived credential here, because nothing shorter is on offer:
# the cluster signs its service account tokens as an in-cluster name
# (kubernetes.default.svc.cluster.local) that AWS cannot reach to verify, so no
# pod can assume a role. All the key opens is reading the cluster's own Secrets.
resource "aws_iam_user" "external_secrets" {
  depends_on = [aws_iam_role_policy.terraform]

  name = local.external_secrets_user_name
}

# The parameters are no more resources here than the Claude Code token is, and
# for the same reason. Among them is the one app key KMS cannot hold: Argo CD
# Image Updater signs its own JWTs inside the cluster, so it needs the PEM.
data "aws_iam_policy_document" "external_secrets" {
  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [local.cluster_secrets_parameters_arn]
  }
}

resource "aws_iam_user_policy" "external_secrets" {
  name   = "read-cluster-secrets"
  user   = aws_iam_user.external_secrets.name
  policy = data.aws_iam_policy_document.external_secrets.json
}

# The access key is not a resource either: aws_iam_access_key would put the
# secret half in the state. `mise run external-secrets:key` mints it into
# Parameter Store, and a workflow of this repository carries it into the
# cluster with its own OIDC identity — the one Secret the operator cannot
# fetch for itself.
data "aws_iam_policy_document" "external_secrets_credential_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.this_repository_subjects
    }
  }
}

# The DO token fetches the kubeconfig the key is applied through.
data "aws_iam_policy_document" "external_secrets_credential" {
  statement {
    effect  = "Allow"
    actions = ["ssm:GetParameter"]
    resources = [
      local.external_secrets_credential_parameters_arn,
      "${local.secret_arn}/digitalocean/cluster",
    ]
  }
}

resource "aws_iam_role" "external_secrets_credential" {
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.external_secrets_role_name
  description        = "Read the operator's access key from Parameter Store, for this repository's External Secrets Credential workflow"
  assume_role_policy = data.aws_iam_policy_document.external_secrets_credential_trust.json
}

resource "aws_iam_role_policy" "external_secrets_credential" {
  name   = "read-external-secrets-credential"
  role   = aws_iam_role.external_secrets_credential.id
  policy = data.aws_iam_policy_document.external_secrets_credential.json
}

# The role CI applies with. Terraform manages the credential it runs as, so a
# change that breaks this trust can only be repaired by a local apply — the
# same exception the cluster bootstrap took.
data "aws_iam_policy_document" "terraform_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.this_repository_subjects
    }
  }
}

# Scoped to the exact ARNs this configuration owns. A wildcard over role/* would
# let a run in this repository mint a role with AdministratorAccess attached,
# which is a shorter path to the account than anything else here.
data "aws_iam_policy_document" "terraform" {
  statement {
    effect  = "Allow"
    actions = ["iam:*"]

    # The identities this apply is about to create are named as strings:
    # reading the ARNs off the resources would order this policy after them, and
    # creating them is exactly what it grants. The rest are existing resources.
    resources = concat([
      aws_iam_openid_connect_provider.github.arn,
      aws_iam_role.claude_code.arn,
      aws_iam_role.terraform.arn,
      "arn:aws:iam::${local.aws_account_id}:role/${local.anthropic_ids_role_name}",
      "arn:aws:iam::${local.aws_account_id}:role/${local.external_secrets_role_name}",
      "arn:aws:iam::${local.aws_account_id}:user/${local.external_secrets_user_name}",
      ], [
      for name in concat(values(local.github_app_role_names), values(local.secret_role_names)) :
      "arn:aws:iam::${local.aws_account_id}:role/${name}"
    ])
  }

  # The credentials the workflow reads before `terraform init` (the rest of the
  # role is for applying).
  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [for name in local.terraform_secrets : "${local.secret_arn}/${name}"]
  }

  # The parameters Terraform does write: ids, not credentials.
  statement {
    effect = "Allow"

    actions = [
      "ssm:AddTagsToResource",
      "ssm:DeleteParameter",
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:ListTagsForResource",
      "ssm:PutParameter",
      "ssm:RemoveTagsFromResource",
    ]

    resources = [local.anthropic_ids_parameters_arn]
  }

  # Listing names no resource. It shows names and never values.
  statement {
    effect    = "Allow"
    actions   = ["ssm:DescribeParameters"]
    resources = ["*"]
  }

  # Neither of these names a resource: the key does not exist yet when it is
  # created, and an alias is only ever found by listing.
  statement {
    effect    = "Allow"
    actions   = ["kms:CreateKey", "kms:ListAliases"]
    resources = ["*"]
  }

  # A key's ARN is not knowable in advance the way a role's name is, so this is
  # held to the account's own keys — and to managing them: kms:Sign,
  # kms:ImportKeyMaterial and kms:PutKeyPolicy are all absent, so a run here can
  # neither sign as an app, replace what a key holds, nor open one to itself.
  statement {
    effect = "Allow"

    actions = [
      "kms:CancelKeyDeletion",
      "kms:CreateAlias",
      "kms:DeleteAlias",
      "kms:DescribeKey",
      "kms:DisableKey",
      "kms:EnableKey",
      "kms:GetKeyPolicy",
      "kms:ListResourceTags",
      "kms:ScheduleKeyDeletion",
      "kms:UpdateAlias",
      "kms:UpdateKeyDescription",
    ]

    resources = [
      "arn:aws:kms:${var.aws_region}:${local.aws_account_id}:alias/*",
      "arn:aws:kms:${var.aws_region}:${local.aws_account_id}:key/*",
    ]
  }

  statement {
    effect = "Allow"

    actions = [
      "budgets:ListTagsForResource",
      "budgets:ModifyBudget",
      "budgets:TagResource",
      "budgets:UntagResource",
      "budgets:ViewBudget",
    ]

    resources = ["arn:aws:budgets::${local.aws_account_id}:budget/${local.budget_name}"]
  }
}

resource "aws_iam_role" "terraform" {
  name               = "github-actions-terraform"
  description        = "Apply this repository's AWS resources from CI"
  assume_role_policy = data.aws_iam_policy_document.terraform_trust.json
}

resource "aws_iam_role_policy" "terraform" {
  name   = "manage-github-actions-identities"
  role   = aws_iam_role.terraform.id
  policy = data.aws_iam_policy_document.terraform.json
}

# Nothing here grows with use: the bill is the KMS keys, a dollar each, so the
# limit sits a key or two above them and a jump past it means something new is
# running in the account. Tax is counted, as it is on the invoice.
resource "aws_budgets_budget" "monthly" {
  depends_on = [aws_iam_role_policy.terraform]

  name         = local.budget_name
  budget_type  = "COST"
  limit_amount = "6"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "ACTUAL"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.access_owner_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    notification_type          = "FORECASTED"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    subscriber_email_addresses = [var.access_owner_email]
  }
}

# The workflows reading secrets that are not this repository's Terraform: one role
# each, trusted for one repository and reading only the parameters listed for it.
# A role listed without any is there for the Terraform state alone, which the
# bucket lets it into (mise run tf:state-bucket).
# A reader that runs on main alone (schedules, dispatches) is trusted on main
# alone, so a pull request's code cannot read what it never needs.
data "aws_iam_policy_document" "secrets_trust" {
  for_each = var.secret_readers

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_owner}/${each.value.repository}:${each.value.main_only ? "ref:refs/heads/main" : "*"}",
        "repo:${var.github_owner}@${var.github_owner_id}/${each.value.repository}@*:${each.value.main_only ? "ref:refs/heads/main" : "*"}",
      ]
    }
  }
}

# The parameters are not resources, for the same reason as the Claude Code token.
data "aws_iam_policy_document" "secrets" {
  for_each = { for name, reader in var.secret_readers : name => reader if length(reader.secrets) > 0 }

  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [for name in each.value.secrets : "${local.secret_arn}/${name}"]
  }
}

resource "aws_iam_role" "secrets" {
  for_each = var.secret_readers

  # Same ordering as the GitHub App roles: iam:CreateRole on this ARN is granted
  # by the policy update in this apply.
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.secret_role_names[each.key]
  description        = length(each.value.secrets) > 0 ? "Read ${join(", ", each.value.secrets)} from Parameter Store, for ${each.value.repository}'s CI" : "Reach the Terraform state, for ${each.value.repository}'s CI"
  assume_role_policy = data.aws_iam_policy_document.secrets_trust[each.key].json
}

resource "aws_iam_role_policy" "secrets" {
  for_each = data.aws_iam_policy_document.secrets

  name   = "read-secrets"
  role   = aws_iam_role.secrets[each.key].id
  policy = each.value.json
}
