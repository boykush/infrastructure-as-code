# These Apps are taking the names they have on GitHub. Each key answers to both names
# until every workflow uses the new one; then github_apps takes the names over and this
# file goes. The keys must never be replaced on the way: material is imported only once.
locals {
  renamed_github_apps = {
    renovate    = "boykush-renovate-app"
    pr-approver = "boykush-pr-approver"
    repo-writer = "boykush-repo-writer"
  }

  renamed_github_app_role_names = { for old, new in local.renamed_github_apps : old => "github-actions-github-app-${new}" }
}

resource "aws_kms_alias" "renamed_github_app" {
  for_each = local.renamed_github_apps

  name          = "alias/github-app-${each.value}"
  target_key_id = aws_kms_external_key.github_app[each.key].id
}

resource "aws_iam_role" "renamed_github_app" {
  for_each   = local.renamed_github_apps
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.renamed_github_app_role_names[each.key]
  description        = "Sign the ${each.value} GitHub App's JWT with its KMS key"
  assume_role_policy = data.aws_iam_policy_document.github_app_trust[each.key].json
}

resource "aws_iam_role_policy" "renamed_github_app" {
  for_each = aws_iam_role.renamed_github_app

  name   = "sign-github-app-jwt"
  role   = each.value.id
  policy = data.aws_iam_policy_document.github_app[each.key].json
}
