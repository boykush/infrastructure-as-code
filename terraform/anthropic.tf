# What a workflow needs to call the Claude API with no key stored anywhere: the
# run's OIDC token is matched against a federation rule here, and Anthropic
# hands back a short-lived token for the rule's service account. It spends the
# Console organization's API credits, not the subscription's usage.
#
# The ids are not secret: they are useless without an OIDC token the rule
# matches. The workflows read them from Parameter Store on every run, so an id
# that changes here reaches them with nothing to copy.

# The rule this configuration itself applies with. Only the Console can create
# one with the org:admin scope, so it is read here and not managed, and neither
# is the issuer behind it: the API refuses changes to an issuer that backs one.
data "anthropic_federation_rule" "terraform" {
  federation_rule_id = var.anthropic_terraform_rule_id
}

# One workspace per use, so its spend shows, and can be capped, on its own.
resource "anthropic_workspace" "livw" {
  name = "livw"
}

resource "anthropic_service_account" "livw_implementer" {
  name        = "livw-implementer"
  description = "Implements boykush/livw's issues through GitHub Agentic Workflows."

  # A rename replaces the account, and the old one cannot be archived while the
  # rule still targets it.
  lifecycle {
    create_before_destroy = true
  }
}

resource "anthropic_workspace_service_account" "livw_implementer" {
  workspace_id       = anthropic_workspace.livw.id
  service_account_id = anthropic_service_account.livw_implementer.id
  workspace_role     = "workspace_developer"
}

resource "anthropic_federation_rule" "livw_implementer" {
  name        = "livw-implementer"
  description = "boykush/livw's implement-aw workflow, on main only."
  issuer_id   = data.anthropic_federation_rule.terraform.issuer_id

  # Claims rather than the sub, which GitHub spells in two ways by the
  # repository's age. The ids keep a recycled name from matching, and
  # workflow_ref keeps the repository's other workflows out.
  match = {
    claims = {
      repository_id       = tostring(var.livw_repository_id)
      repository_owner_id = tostring(var.github_owner_id)
      ref                 = "refs/heads/main"
      workflow_ref        = "${var.github_owner}/livw/.github/workflows/implement-aw.lock.yml@refs/heads/main"
    }
  }

  oauth_scope  = "workspace:developer"
  workspace_id = anthropic_workspace.livw.id
  target = {
    service_account = {
      service_account_id = anthropic_service_account.livw_implementer.id
    }
  }

  depends_on = [anthropic_workspace_service_account.livw_implementer]
}

# Terraform may hold this one, unlike the tokens in aws.tf: a plain String, with
# nothing in it that the state must not show.
resource "aws_ssm_parameter" "livw_anthropic_ids" {
  # CI may write it only once this apply has widened its role.
  depends_on = [aws_iam_role_policy.terraform]

  name        = "${local.anthropic_ids_parameter_path}/livw"
  description = "Ids livw's implement-aw workflow exchanges its OIDC token with."
  type        = "String"
  value = jsonencode({
    federation-rule-id = anthropic_federation_rule.livw_implementer.id
    organization-id    = var.anthropic_organization_id
    service-account-id = anthropic_service_account.livw_implementer.id
    workspace-id       = anthropic_workspace.livw.id
  })
}

# Main alone, as the federation rules are: the ids are of no use elsewhere.
data "aws_iam_policy_document" "anthropic_ids_trust" {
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
        "repo:${var.github_owner}/livw:ref:refs/heads/main",
        "repo:${var.github_owner}@${var.github_owner_id}/livw@*:ref:refs/heads/main",
      ]
    }
  }
}

data "aws_iam_policy_document" "anthropic_ids" {
  statement {
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [local.anthropic_ids_parameters_arn]
  }
}

resource "aws_iam_role" "anthropic_ids" {
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.anthropic_ids_role_name
  description        = "Read the Anthropic ids from Parameter Store, for workflows that call the Claude API through WIF"
  assume_role_policy = data.aws_iam_policy_document.anthropic_ids_trust.json
}

resource "aws_iam_role_policy" "anthropic_ids" {
  name   = "read-anthropic-ids"
  role   = aws_iam_role.anthropic_ids.id
  policy = data.aws_iam_policy_document.anthropic_ids.json
}
