# terraform-ci is becoming boykush-github-management, the App's name on GitHub. Its
# one key answers to both names until github-management's workflows use the new one;
# then github_apps takes the name over and this file goes. The key must never be
# replaced on the way: its material can be imported only once.
locals {
  github_management_role_name = "github-actions-github-app-boykush-github-management"
}

resource "aws_kms_alias" "github_management" {
  name          = "alias/github-app-boykush-github-management"
  target_key_id = aws_kms_external_key.github_app["terraform-ci"].id
}

resource "aws_iam_role" "github_management" {
  depends_on = [aws_iam_role_policy.terraform]

  name               = local.github_management_role_name
  description        = "Sign the boykush-github-management GitHub App's JWT with its KMS key"
  assume_role_policy = data.aws_iam_policy_document.github_app_trust["terraform-ci"].json
}

resource "aws_iam_role_policy" "github_management" {
  name   = "sign-github-app-jwt"
  role   = aws_iam_role.github_management.id
  policy = data.aws_iam_policy_document.github_app["terraform-ci"].json
}
