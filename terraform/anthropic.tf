# What a workflow needs to call the Claude API with no key stored anywhere: the
# run's OIDC token is matched against a federation rule here, and Anthropic
# hands back a short-lived token for the rule's service account. It spends the
# Console organization's API credits, not the subscription's usage.
#
# The ids are not secret: they are useless without an OIDC token the rule
# matches, so the workflows write them out.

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
