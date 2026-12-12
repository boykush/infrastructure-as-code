# Authentication comes from DIGITALOCEAN_ACCESS_TOKEN, a custom-scoped PAT whose scopes
# are listed in the TechDocs of /secrets/digitalocean/cluster. Set locally; CI reads it
# from that parameter. The provider also accepts DIGITALOCEAN_TOKEN; this name is the
# one doctl reads too, so one covers both tools.
provider "digitalocean" {}

# Authentication comes from CLOUDFLARE_API_TOKEN, a scoped Account API token
# rather than the account-wide global key, read from /secrets/cloudflare/edge in
# CI. The permissions it carries are in that parameter's TechDocs.
provider "cloudflare" {}

# Authentication comes from the environment: a local profile or SSO session on
# a workstation, and in CI the github-actions-terraform role assumed through
# GitHub's OIDC. There is no access key to hold anywhere.
provider "aws" {
  region = var.aws_region
}
